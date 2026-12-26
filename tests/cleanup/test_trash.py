"""kuwai-cleanup trash: each skill by its own path; a folder outside the skills folders keeps
its files unless asked; the undo journal keeps every batch and what couldn't go back."""
import importlib.machinery
import importlib.util
import json
import os
from types import SimpleNamespace
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]


@pytest.fixture
def world(tmp_path, monkeypatch):
    loader = importlib.machinery.SourceFileLoader("kuwai_cleanup", str(ROOT / "bin/kuwai-cleanup"))
    spec = importlib.util.spec_from_loader("kuwai_cleanup", loader)
    m = importlib.util.module_from_spec(spec)
    loader.exec_module(m)
    home = tmp_path / "home"
    store, claude = home / ".agents/skills", home / ".claude/skills"
    for d in (store, claude):
        d.mkdir(parents=True)
    monkeypatch.setattr(m, "AGENT_DIRS", [claude, store])
    monkeypatch.setattr(m, "STORE", store)
    monkeypatch.setattr(m, "busy_paths", lambda paths: set())
    monkeypatch.setattr(m, "STATE", tmp_path / "state")
    monkeypatch.setattr(m, "JOURNAL", tmp_path / "state/cleanup-undo.json")
    monkeypatch.setattr(m, "CACHE", tmp_path / "cache")
    trash = tmp_path / "trash"
    trash.mkdir()

    monkeypatch.setattr(m, "HOME", home)
    m.entries = {}
    m.real_gio = m.gio

    def fake_gio(command, *args):
        if command == "--list":
            return SimpleNamespace(stdout="".join(f"{uri}\t{origin}\n" for uri, origin in m.entries.items()))
        if command == "--restore":
            uri, = args
            path = Path(m.entries[uri])
            assert not os.path.lexists(path)
            (trash / uri.split("/")[-1]).rename(path)
            del m.entries[uri]
        else:
            assert command == "--"
            path = Path(args[0])
            dest = trash / path.name
            while dest.exists():
                dest = dest.with_name(dest.name + ".1")
            path.rename(dest)
            m.entries["trash:///" + dest.name] = str(path)
        return SimpleNamespace(stdout="")
    monkeypatch.setattr(m, "gio", fake_gio)

    def skill(where, name):
        d = where / name
        d.mkdir(parents=True)
        (d / "SKILL.md").write_text(f"---\nname: {name}\ndescription: d\n---\n")
        return d
    return m, home, store, claude, trash, skill


def test_one_copy_by_path_leaves_its_namesake(world, capsys):
    m, home, store, claude, trash, skill = world
    a, b = skill(store, "dup"), skill(claude, "dup")
    assert m.trash_skills([str(a.resolve())]) == 1
    assert m.trash_skills([str(b.resolve())]) == 0
    assert a.exists() and not b.exists()
    assert m.trash_skills(["dup"]) == 1, "a bare name is not a path"


def test_an_external_target_loses_only_its_links(world, tmp_path):
    m, home, store, claude, trash, skill = world
    checkout = skill(tmp_path / "Projects/mine", "dev-skill")
    (claude / "dev-skill").symlink_to(checkout)
    assert m.trash_skills([str(checkout.resolve())]) == 0
    assert checkout.is_dir(), "your checkout stays"
    assert not (claude / "dev-skill").exists()
    rec = json.loads(m.JOURNAL.read_text())
    assert rec[-1]["moved"][0]["kind"] == "unlink"
    assert m.restore() == 0
    assert (claude / "dev-skill").is_symlink()


def test_restore_keeps_what_it_could_not_put_back_and_earlier_batches(world, monkeypatch):
    m, home, store, claude, trash, skill = world
    one, two = skill(claude, "one"), skill(claude, "two")
    m.trash_skills([str(one.resolve())])
    m.trash_skills([str(two.resolve())])
    monkeypatch.setattr(m, "gio", lambda *args: None)
    assert m.restore() == 1
    b = m.batches()
    assert len(b) == 2 and b[-1]["moved"][0]["path"].endswith("two"), "the failed batch stays to retry"


def test_ambiguous_trash_and_existing_files_are_kept(world, monkeypatch):
    m, home, store, claude, trash, skill = world
    p = str(claude / "sample")
    m.save_batches([{"moved": [{"path": p, "links": []}]}, {"moved": [{"path": str(store / "another")}]}])
    key = m.batch_id(m.batches()[0])
    monkeypatch.setattr(m, "trash_entries", lambda: {"trash:///old": p, "trash:///new": p})
    monkeypatch.setattr(m.subprocess, "run", lambda *a, **kw: pytest.fail("ambiguous restore"))
    assert m.restore(key) == 1
    assert len(m.batches()) == 2
    assert len(m.recovery()) == 1
    Path(p).mkdir()
    monkeypatch.setattr(m, "trash_entries", lambda: {"trash:///new": p})
    assert m.restore(key) == 1


def test_incomplete_history_and_shared_skills_stay_out_of_bulk_selection(world, monkeypatch):
    m, home, store, claude, trash, skill = world
    skill(store, "shared")
    skill(claude, "local")
    monkeypatch.setattr(m, "leftovers", lambda: [])
    monkeypatch.setattr(m, "usage", lambda days: None)
    assert m.report(30, True)["unused"] == []
    monkeypatch.setattr(m, "usage", lambda days: ({}, {str(home / ".codex/skills")}))
    assert m.report(30, True)["unused"] == []
    monkeypatch.setattr(m, "usage", lambda days: ({}, {str(claude), str(store)}))
    assert [r["name"] for r in m.report(30, True)["unused"]] == ["local"]


def test_gio_timeout_preserves_sources_and_recovery(world, monkeypatch):
    m, home, store, claude, trash, skill = world
    def timeout(argv, **kwargs):
        assert kwargs["timeout"] == 30
        raise m.subprocess.TimeoutExpired(argv, kwargs["timeout"])
    monkeypatch.setattr(m, "gio", m.real_gio)
    monkeypatch.setattr(m.subprocess, "run", timeout)
    assert m.gio("--", str(home / "untouched")) is None
    m.save_batches([{"moved": [{"kind": "trash", "path": str(home / "sample"), "links": []}]}])
    assert m.restore() == 1
    assert len(m.recovery()) == 1
    for args in (["trash", "--checked"], ["trash-path", "--checked", "bad"]):
        assert m.main(args) == 1


def test_namespaced_plugins_and_unusual_filenames_keep_usage_measurable(world, monkeypatch):
    m, home, store, claude, trash, skill = world
    root = claude.parent / "projects"
    root.mkdir()
    (root / "file:with\ncolon.jsonl").write_text('{"skill":"plugin:team:used"}\n<command-name>/tool:other</command-name>\n')
    monkeypatch.setattr(m, "TRANSCRIPTS", [root])
    skill(claude, "used")
    skill(claude, "other")
    skill(claude, "unused")
    measured = m.usage(30)
    assert measured and set(measured[0]) == {"used", "other"}
    assert [s["name"] for s in m.skills() if m.eligible_skill(s, measured)] == ["unused"]


def test_interrupted_move_recovers_only_new_uri_and_keeps_previous_moves(world, monkeypatch):
    m, home, store, claude, trash, skill = world
    first, second = [skill(claude, name) for name in ("first", "second")]
    old = trash / "second"
    old.mkdir()
    m.entries["trash:///second"] = str(second)
    original = m.gio

    def interrupt(command, *args):
        result = original(command, *args)
        if command == "--" and args[0] == str(second):
            raise KeyboardInterrupt
        return result

    with monkeypatch.context() as patch:
        patch.setattr(m, "gio", interrupt)
        with pytest.raises(KeyboardInterrupt):
            m.main(["trash", str(first), str(second)])
    assert not first.exists() and not second.exists()
    assert m.JOURNAL.stat().st_mode & 0o777 == 0o600
    assert m.recovery()[0]["count"] == 2
    assert m.main(["restore"]) == 0
    assert first.is_dir() and (second / "SKILL.md").exists() and old.exists()


def test_undo_is_bound_to_its_batch_and_plain_restore_skips_blocked(world, capsys):
    m, home, store, claude, trash, skill = world
    a, b = [skill(claude, name) for name in ("one", "two")]
    for path in (a, b):
        assert m.main(["trash", str(path)]) == 0
        latest = json.loads(capsys.readouterr().out)["batchId"]
    b.write_text("newer")
    assert m.main(["restore", latest]) == 1 and not a.exists()
    assert "exists" in json.loads(capsys.readouterr().out)["failures"][0]["reason"]
    assert m.main(["restore"]) == 0
    assert a.is_dir() and b.read_text() == "newer"
    assert [row["id"] for row in m.recovery()] == [latest]


def test_relative_link_conflicts_are_reported_and_retryable(world, capsys):
    m, home, store, claude, trash, skill = world
    checkout = skill(home / "Projects", "example")
    link = claude / "example"
    target = "../../Projects/./example"
    link.symlink_to(target)
    assert m.main(["trash", str(checkout)]) == 0
    capsys.readouterr()
    link.write_text("replacement")
    assert m.main(["restore"]) == 1
    outcome = json.loads(capsys.readouterr().out)
    assert outcome["failures"][0]["path"] == str(link)
    assert link.read_text() == "replacement"
    link.unlink()
    assert m.main(["restore"]) == 0 and os.readlink(link) == target


def test_emptied_trash_not_counted_and_offline_trash_not_forgotten(world, monkeypatch):
    m, home, store, claude, trash, skill = world
    paths = [str(skill(claude, name)) for name in ("gone", "left")]
    assert m.main(["trash", *paths]) == 0
    del m.entries["trash:///gone"]
    row, = m.recovery()
    assert row["count"] == 1 and row["label"] == "left"
    with monkeypatch.context() as patch:
        patch.setattr(m, "trash_entries", lambda: None)
        assert m.recovery()[0]["count"] is None
        assert m.restore() == 1
    assert m.restore() == 1
    assert Path(paths[1]).is_dir() and not Path(paths[0]).exists()
    assert m.recovery() == []


def test_failed_move_keeps_other_items_recoverable(world, monkeypatch, capsys):
    m, home, store, claude, trash, skill = world
    a, b = [str(skill(claude, name)) for name in ("one", "two")]
    original = m.gio
    monkeypatch.setattr(m, "gio", lambda *args: None if args == ("--", b) else original(*args))
    assert m.main(["trash", a, b]) == 1
    result = json.loads(capsys.readouterr().out)
    assert result["moved"] == [a] and result["failed"] == [b]
    assert result["failures"][0]["path"] == b and result["failures"][0]["reason"]
    assert m.restore(result["batchId"]) == 0


def test_write_failure_leaves_source_in_place(world, monkeypatch):
    m, home, store, claude, trash, skill = world
    path = skill(claude, "original")

    def full(*args):
        raise OSError("no space")

    monkeypatch.setattr(m, "save_batches", full)
    with pytest.raises(OSError):
        m.main(["trash", str(path)])
    assert path.is_dir() and not m.entries


def test_reused_trash_uri_cannot_be_claimed_by_a_previous_batch(world):
    m, home, store, claude, trash, skill = world
    item = skill(claude, "duplicate")
    assert m.main(["trash", str(item)]) == 0
    old_id = m.recovery()[0]["id"]
    (trash / "duplicate").rename(trash / "discarded")
    m.entries.clear()
    skill(claude, "duplicate")
    assert m.main(["trash", str(item)]) == 0
    latest, = m.recovery()
    assert latest["id"] != old_id
    assert m.main(["restore", old_id]) == 1 and not item.exists()
    assert m.main(["restore", latest["id"]]) == 0


def test_gio_restore_failure_does_not_unexpectedly_restore_an_older_batch(world, monkeypatch):
    m, home, store, claude, trash, skill = world
    for name in ("first", "second"):
        assert m.main(["trash", str(skill(claude, name))]) == 0
    original = m.gio
    monkeypatch.setattr(m, "gio", lambda *args: None if args == ("--restore", "trash:///second") else original(*args))
    assert m.main(["restore"]) == 1
    assert len(m.recovery()) == 2 and not (claude / "first").exists()


def test_unreadable_history_is_never_silently_replaced(world):
    m, home, store, claude, trash, skill = world
    path = skill(claude, "untouched")
    m.JOURNAL.parent.mkdir()
    m.JOURNAL.write_text("[")
    with pytest.raises(ValueError):
        m.main(["trash", str(path)])
    assert m.JOURNAL.read_text() == "[" and path.exists()


def test_replacement_while_journaling_is_never_moved(world, monkeypatch):
    m, home, store, claude, trash, skill = world
    path = skill(claude, "changed")
    original = m.save_batches

    def replace(batches):
        original(batches)
        if batches:
            path.rename(claude / "old")
            path.mkdir()

    monkeypatch.setattr(m, "save_batches", replace)
    assert m.main(["trash", str(path)]) == 1
    assert path.is_dir() and not m.entries and not m.batches()
