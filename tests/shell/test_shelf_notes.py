import json
import os
from pathlib import Path
import subprocess
import sys
import time

import pytest

LIB = Path(__file__).resolve().parents[2] / "lib"


def helper(name, *args, body="", ok=True):
    result = subprocess.run([sys.executable, LIB / f"kuwai_{name}.py", *args], input=body, text=True,
                            capture_output=True, env={"PATH": "/nonexistent"}, timeout=5)
    assert (result.returncode == 0) == ok, result.stderr
    return result.stdout.strip()


def test_private_shelf_hides_missing_and_keeps_folders(tmp_path):
    state = tmp_path / "state" / "kuwai" / "shelf.json"
    paths = [tmp_path / f"file #{i}" for i in range(203)]
    for path in paths:
        path.touch()
    saved = [*map(str, paths), str(tmp_path), str(paths[-1]), "../unsafe", None, 1]
    helper("shelf", "save", state, body=json.dumps(saved))
    assert state.stat().st_mode & 0o777 == 0o600
    assert state.parent.stat().st_mode & 0o777 == 0o700
    assert len(json.loads(state.read_text())) == 200
    previous = state.stat().st_ino
    paths[-1].unlink()
    assert json.loads(helper("shelf", "load", state)) == [*map(str, paths[4:-1]), str(tmp_path)]
    assert json.loads(state.read_text())[-2]["path"] == str(paths[-1])
    assert state.stat().st_ino != previous
    state.write_text("{")
    assert helper("shelf", "load", state) == "[]"


@pytest.mark.parametrize("available,fail,status", [("", False, 3), ("a\nb", False, 4),
                                                    ("peer", True, 6), ("peer", False, 0)])
def test_share_requires_one_reachable_device(tmp_path, monkeypatch, available, fail, status):
    monkeypatch.syspath_prepend(str(LIB))
    import kuwai_shelf
    source = tmp_path / "Spaced ; 'quotes'"
    source.touch()
    calls = []

    def fake(argv, **kwargs):
        calls.append(argv)
        assert kwargs["timeout"] and kwargs["check"]
        if fail and "--share" in argv:
            raise subprocess.CalledProcessError(1, argv)
        return subprocess.CompletedProcess(argv, 0, available)

    monkeypatch.setattr(kuwai_shelf.subprocess, "run", fake)
    assert kuwai_shelf.share(str(source)) == status
    assert calls[0] == ["kdeconnect-cli", "-a", "--id-only"]
    assert calls[1:] == ([["kdeconnect-cli", "-d", "peer", "--share", str(source)]] if available == "peer" else [])


def test_notes_folder_search_and_nondestructive_restore(tmp_path):
    root = tmp_path / "Notes"
    folder = root / "Work & study"
    note = folder / "one.md"
    helper("notes", "mkdir", root, folder)
    assert json.loads(helper("notes", "list", root, root))["folders"] == [folder.name]
    helper("notes", "create", root, note, body="Study")
    helper("notes", "create", root, note, body="overwrite", ok=False)
    helper("notes", "write", root, note, body="# Study\nA Straße appears")
    result = json.loads(helper("notes", "list", root, folder, body="STRASSE"))
    assert result["rows"][0][1:] == ["one.md", True]
    assert not json.loads(helper("notes", "list", root, folder, body="missing"))["rows"][0][2]
    token = helper("notes", "delete", root, note)
    assert not note.exists()
    note.write_text("new")
    helper("notes", "restore", root, note, token, ok=False)
    assert note.read_text() == "new"
    note.unlink()
    helper("notes", "restore", root, note, token)
    assert json.loads(helper("notes", "read", root, note))["text"] == "# Study\nA Straße appears"
    helper("notes", "append", root, root / "inbox.md", body="hello")
    helper("notes", "delete", root, root / "inbox.md", ok=False)


def test_notes_never_follow_symlinks_or_traversal(tmp_path):
    root = tmp_path / "Notes"
    root.mkdir()
    outside = tmp_path / "outside.md"
    outside.write_text("kept")
    (root / "escape").symlink_to(tmp_path)
    (root / "link.md").symlink_to(outside)
    assert json.loads(helper("notes", "list", root, root, body="kept")) == {"rows": [], "folders": []}
    for target in [root / ".." / outside.name, root / "escape" / outside.name, root / "link.md", outside]:
        for action in ("read", "write", "append", "delete", "ensure", "editor"):
            helper("notes", action, root, target, body="bad", ok=False)
    for part in ["escape/new", "../new", ".secret", "bad\\name", "a..b"]:
        helper("notes", "mkdir", root, root / part, ok=False)
    helper("notes", "list", root, root / "escape", ok=False)
    assert outside.read_text() == "kept"
    assert not (tmp_path / "new").exists()


def test_notes_trash_directory_cannot_redirect_delete(tmp_path):
    root = tmp_path / "Notes"
    note = root / "plan.md"
    helper("notes", "create", root, note, body="Plans")
    (root / ".kuwai-trash").symlink_to(tmp_path)
    helper("notes", "delete", root, note, ok=False)
    assert note.read_text() == "# Plans\n\n"


def test_notes_detect_external_changes_and_allow_explicit_overwrite(tmp_path):
    root = tmp_path / "Notes"
    note = root / "inbox.md"

    def read():
        return json.loads(helper("notes", "read", root, note))

    assert read() == {"text": "", "mtime_ns": "missing"}
    body = "# Draft\nStraße\n\n"
    saved = json.loads(helper("notes", "write", root, note, "missing", body=body))
    assert saved == {"mtime_ns": str(note.stat().st_mtime_ns)}
    assert read() == {"text": body, **saved}
    edited = json.loads(helper("notes", "write", root, note, saved["mtime_ns"], body="Second"))
    note.write_text("External")
    stamp = int(edited["mtime_ns"]) + 100
    os.utime(note, ns=(stamp, stamp))
    for expected in (edited["mtime_ns"], "missing"):
        result = helper("notes", "write", root, note, expected, body="Lost", ok=False)
        assert json.loads(result)["conflict"] is True
        assert note.read_text() == "External"
    forced = json.loads(helper("notes", "write", root, note, body=body))
    assert read() == {"text": body, **forced}
    note.unlink()
    assert json.loads(helper("notes", "write", root, note, forced["mtime_ns"], ok=False))["conflict"]
    assert not note.exists()
    assert list(root.iterdir()) == []


def test_search_descends_only_into_visible_real_folders(tmp_path):
    root = tmp_path / "Notes"
    for folder in ["A/week 1", "B", ".kuwai-trash/token", "A/.hidden", "bad..dir"]:
        where = root / folder
        where.mkdir(parents=True)
        (where / "same.md").write_text("Straße")
    (root / "B/loop").symlink_to(root)
    (root / "A/alias").symlink_to(root / "B")
    (root / "B/link.md").symlink_to(root / "A/week 1/same.md")
    (root / "B/.private.md").write_text("Straße")
    (root / "B/ignore.txt").write_text("Straße")
    assert json.loads(helper("notes", "list", root, root)) == {"folders": ["A", "B"], "rows": []}
    found = json.loads(helper("notes", "list", root, root, body="STRASSE"))
    assert sorted(r[1:] for r in found["rows"]) == [["A/week 1/same.md", True], ["B/same.md", True]]
    assert found["folders"] == ["A", "B"]
    helper("notes", "list", root, root / "A/../B", body="STRASSE", ok=False)


def test_notes_trash_prunes_only_entries_older_than_thirty_days(tmp_path):
    root = tmp_path / "Notes"
    note = root / "plan.md"
    trash = root / ".kuwai-trash"

    def discard():
        helper("notes", "create", root, note)
        return trash / helper("notes", "delete", root, note)

    stale, recent = discard(), discard()
    for entry, days in [(stale, 31), (recent, 29)]:
        stamp = time.time() - days * 86400
        os.utime(entry, (stamp, stamp))
    link = trash / "link"
    link.symlink_to(recent)
    latest = discard()
    assert not stale.exists()
    assert recent.exists() and latest.exists() and link.is_symlink()


def test_shelf_missing_grace_survives_saves_and_remount(tmp_path):
    state = tmp_path / "shelf.json"
    drive = tmp_path / "drive"
    state.write_text(json.dumps([str(drive)]))
    assert helper("shelf", "load", state) == "[]"
    missing, = json.loads(state.read_text())
    assert missing["path"] == str(drive)
    assert 0 <= time.time() - missing["missing_since"] < 60
    helper("shelf", "save", state, body=json.dumps([str(tmp_path)]))
    assert json.loads(helper("shelf", "load", state)) == [str(tmp_path)]
    assert missing in json.loads(state.read_text())
    assert json.loads(helper("shelf", "status", state)) == {"paths": [str(tmp_path)], "missing": True}
    drive.mkdir()
    for _ in range(2):
        helper("shelf", "save", state, body=json.dumps([str(tmp_path)]))
    assert json.loads(helper("shelf", "status", state)) == {"paths": [str(drive), str(tmp_path)], "missing": False}
    assert json.loads(state.read_text()) == [str(drive), str(tmp_path)]
    drive.rmdir()
    helper("shelf", "load", state)
    helper("shelf", "save", state, body="[]")
    drive.mkdir()
    assert json.loads(helper("shelf", "load", state)) == []


def test_shelf_prunes_expired_missing_items_without_extending_grace(tmp_path):
    state = tmp_path / "shelf.json"
    recent, stale = [{"path": str(tmp_path / str(days)), "missing_since": time.time() - days * 86400}
                     for days in (6, 8)]
    state.write_text(json.dumps([stale, recent, {"path": str(tmp_path), "missing_since": None}]))
    assert json.loads(helper("shelf", "load", state)) == [str(tmp_path)]
    assert json.loads(state.read_text()) == [recent, str(tmp_path)]
    helper("shelf", "save", state, body=json.dumps({"paths": [], "clear": False}))
    assert json.loads(state.read_text()) == [recent]
    helper("shelf", "save", state, body=json.dumps({"paths": [str(tmp_path)], "clear": True}))
    assert json.loads(state.read_text()) == [str(tmp_path)]


def test_drop_shelf_migrates_legacy_state_and_shares_multiple_files(tmp_path, monkeypatch):
    legacy = tmp_path / "shelf.json"
    modern = tmp_path / "drop-shelf.json"
    a = tmp_path / "a.txt"
    b = tmp_path / "b.txt"
    missing = tmp_path / "gone.txt"
    a.write_text("one")
    b.write_text("two")
    legacy.write_text(json.dumps([str(a), str(missing), str(b)]))
    assert json.loads(helper("shelf", "load", modern)) == [str(a), str(b)]
    assert modern.exists()
    monkeypatch.syspath_prepend(str(LIB))
    import kuwai_shelf
    sent = []

    def fake(argv, **kwargs):
        sent.append(argv)
        if "--id-only" in argv:
            return subprocess.CompletedProcess(argv, 0, "phone-1\n")
        return subprocess.CompletedProcess(argv, 0, "")

    monkeypatch.setattr(kuwai_shelf.subprocess, "run", fake)
    assert kuwai_shelf.share(str(a), str(b)) == 0
    assert sent == [
        ["kdeconnect-cli", "-a", "--id-only"],
        ["kdeconnect-cli", "-d", "phone-1", "--share", str(a)],
        ["kdeconnect-cli", "-d", "phone-1", "--share", str(b)],
    ]
    assert kuwai_shelf.share(str(a), str(missing)) == 2


def test_notes_search_respects_depth_3_returns_snippets_and_resolves_visual_editor(tmp_path, monkeypatch):
    root = tmp_path / "Notes"
    d3 = root / "l1" / "l2" / "l3"
    d4 = d3 / "l4"
    for folder in (d4, root / ".git", root / ".obsidian"):
        folder.mkdir(parents=True)
    (d3 / "found.md").write_text("# Plan\nship the   release   today\n")
    (d4 / "deep.md").write_text("ship the release today\n")
    (root / ".git" / "ignored.md").write_text("ship the release today\n")
    (root / ".obsidian" / "ignored.md").write_text("ship the release today\n")
    found = json.loads(helper("notes", "list", root, root, body="release"))
    assert [r[1:] for r in found["rows"]] == [["l1/l2/l3/found.md", True]]
    assert found["snippets"] == {"l1/l2/l3/found.md": "ship the release today"}

    monkeypatch.syspath_prepend(str(LIB))
    import kuwai_notes
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    for name in ("myvis", "myed", "nvim"):
        exe = bin_dir / name
        exe.write_text("#!/bin/sh\n")
        exe.chmod(0o755)
    monkeypatch.setenv("PATH", str(bin_dir))
    monkeypatch.setenv("VISUAL", "myvis -w")
    monkeypatch.setenv("EDITOR", "myed")
    assert kuwai_notes.resolve_editor() == (str(bin_dir / "myvis"), ["-w"])
    monkeypatch.delenv("VISUAL")
    assert kuwai_notes.resolve_editor() == (str(bin_dir / "myed"), [])
    monkeypatch.setenv("EDITOR", "nonexistent-editor")
    assert kuwai_notes.resolve_editor() == (str(bin_dir / "nvim"), [])
