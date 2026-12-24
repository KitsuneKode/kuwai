"""`kuwai update undo` before and around root: what you read first, and what a run says afterwards."""
import importlib.machinery
import importlib.util
import json
import os
import sys
from pathlib import Path
from types import SimpleNamespace

import pytest
from undo_world import DAY, World

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_undo  # noqa: E402


@pytest.fixture
def w(tmp_path, monkeypatch):
    world = World(tmp_path / "machine")
    monkeypatch.setattr(kuwai_undo, "ELSEWHERE", world.elsewhere())
    return world


@pytest.fixture
def m(tmp_path, monkeypatch, w):
    loader = importlib.machinery.SourceFileLoader("undo_updater", str(ROOT / "bin/kuwai-update"))
    mod = importlib.util.module_from_spec(importlib.util.spec_from_loader("undo_updater", loader))
    loader.exec_module(mod)
    for name in ("STATE", "LOG_DIR", "RUNTIME", "CACHE", "AUR_DIR"):
        monkeypatch.setattr(mod, name, str(tmp_path / name.lower()))
    monkeypatch.setattr(mod, "EVENTS", str(tmp_path / "events.jsonl"))
    monkeypatch.setattr(mod, "LOCK", str(tmp_path / "lock"))
    monkeypatch.setattr(mod, "MODULES", str(w.modules))
    monkeypatch.setattr(mod, "platform", lambda: "arch")
    monkeypatch.setattr(mod, "helper_ok", lambda: True)
    monkeypatch.setattr(mod, "agent_missing", lambda: False)
    monkeypatch.setattr(mod, "this_boot", lambda: "boot")
    monkeypatch.setattr(mod, "failed_services", lambda: [])
    monkeypatch.setattr(mod, "check_disk_space", lambda *a: "")
    monkeypatch.setattr(mod.kuwai_stale_apps, "stale_running_apps", lambda: [])
    monkeypatch.setattr(mod, "repo_of", lambda names: {n: "extra" for n in names})
    mod.started = []
    monkeypatch.setattr(mod, "sh", lambda cmd, **kw: mod.started.append(cmd) or SimpleNamespace(stdout="", stderr="", returncode=3 if "is-active" in cmd else 0))
    mod.answer, mod.lines, mod.refused = 0, [], None

    class FakeRoot:
        def __init__(self, R):
            self.R, self.helper, self.prompts, self.transaction = R, True, 1, None

        def open(self, binding=None):
            mod.opened = binding
            return 0

        def run(self, op, **kw):
            assert op == "undo" and set(kw) == {"progress"}
            for line in mod.lines:
                self.R.line(line, kw["progress"])
            if mod.refused:
                self.refused = mod.refused
            return mod.answer

        def close(self):
            pass
    monkeypatch.setattr(mod, "Root", FakeRoot)

    def done():
        evs = [json.loads(line) for line in open(mod.EVENTS)]
        return evs[-1], [e["msg"] for e in evs if e["e"] == "error"]
    mod.done = done
    return mod


def test_the_review_says_what_goes_back_and_what_stays(m, w):
    for n in ("firefox", "yay-bin"):
        w.install(n, "1-1", at=DAY - 10)
    w.keep("firefox", "1-1")
    w.update(("upgraded", "firefox", "1-1", "2-1"))
    w.transaction("pacman -U /home/x/yay-bin-2-1-any.pkg.tar.zst", [("upgraded", "yay-bin", "1-1", "2-1")])
    r = kuwai_undo.review(m.tools())
    assert r["possible"] and r["packages"] == [{"name": "firefox", "from": "2-1", "to": "1-1"}]
    assert r["built"] == ["yay-bin"] and r["missing"] == []
    text = kuwai_undo.in_words(r)
    assert "1 package goes back" in text and "firefox  2-1 → 1-1" in text and "1 AUR package stays at the newer version" in text
    assert m.kuwai_undo.summary(m.tools()) == {"possible": True, "at": r["at"], "count": 1}


def test_the_running_kernel_is_warned_about_first(m, w, monkeypatch):
    for n in ("bash", "linux-zen", "linux-zen-headers"):
        w.install(n, "1-1", at=DAY - 10)
        w.keep(n, "1-1")
    release = os.uname().release
    w.kernel("linux-zen", "2-1", release)
    w.update(*[("upgraded", n, "1-1", "2-1") for n in ("bash", "linux-zen", "linux-zen-headers")])
    r = kuwai_undo.review(m.tools())
    assert r["losesModules"] and r["restart"] == ["the kernel"]
    assert kuwai_undo.notes(r)[0]["title"] == "Restart right after"
    w.kernel("linux-zen", "2-1", "another")
    r = kuwai_undo.review(m.tools())
    assert not r["losesModules"] and kuwai_undo.notes(r)[0]["title"] == "Needs a restart"


def test_missing_packages_are_named_and_only_archs_can_come_back(m, w, monkeypatch):
    w.typical()
    (w.cache / "mesa-1:26.2.1-1-x86_64.pkg.tar.zst").unlink()
    r = kuwai_undo.review(m.tools())
    assert r["missing"] == ["mesa"] and "Arch archive" in kuwai_undo.in_words(r)
    monkeypatch.setattr(m, "repo_of", lambda names: {n: "chaotic-aur" for n in names})
    r = kuwai_undo.review(m.tools())
    assert not r["possible"] and r["reason"] == "elsewhere" and r["names"] == ["mesa"]
    assert kuwai_undo.summary(m.tools()) == {"possible": False}


def test_one_package_is_answered_with_the_reason(m, capsys):
    assert m.main(["undo", "firefox"]) == 2
    assert "Arch doesn't support a mix" in capsys.readouterr().err


def test_nothing_starts_without_a_yes(m, w, monkeypatch, capsys):
    w.typical()
    monkeypatch.setattr(sys.stdin, "isatty", lambda: False, raising=False)
    assert m.main(["undo"]) == 0
    assert "Nothing was changed" in capsys.readouterr().out
    monkeypatch.setattr(sys.stdin, "isatty", lambda: True, raising=False)
    for answer in ("", "n", "maybe"):
        assert kuwai_undo.command(m.tools(), [], ask=lambda q, a=answer: a) == 0
    assert not m.started
    monkeypatch.setattr(m, "follow", lambda: 0)
    asked = []
    (w.cache / "mesa-1:26.2.1-1-x86_64.pkg.tar.zst").unlink()
    assert kuwai_undo.command(m.tools(), [], ask=lambda q: asked.append(q) or "y") == 0
    assert "Fetch 1 older package and undo" in asked[0]
    run = next(c for c in m.started if c[0] == "systemd-run")
    assert run[-3:] == ["run", "--undo=" + kuwai_undo.review(m.tools())["token"], "--fetch=1"]


def test_an_undo_runs_alone_and_as_reviewed(m):
    good = "--undo=2:" + "a" * 64
    assert kuwai_undo.wanted([good]) == ("2:" + "a" * 64, 0) and kuwai_undo.wanted([good, "--fetch=3"])[1] == 3
    assert kuwai_undo.wanted(["--repo", "--prune-cache"]) is None
    for bad in (["--undo"], ["--undo=linux"], [good, "--repo"], ["--repo", good], [good, "--fetch=0"], [good, "--fetch=1", "--repo"]):
        with pytest.raises(SystemExit):
            kuwai_undo.wanted(bad)


def test_a_finished_undo_says_how_many_and_what_to_restart(m):
    m.lines = ["(1/2) downgrading systemd...", "(2/2) downgrading mesa..."]
    assert m.run_locked(["--undo=2:" + "a" * 64, "--fetch=1"]) == 0
    done, errors = m.done()
    assert m.opened == {"undo": "2:" + "a" * 64, "fetch": 1} and not errors
    assert done["ok"] and done["undone"] == 2 and done["restartWhy"] == ["systemd", "graphics drivers"]
    assert "2 packages went back" in m.human(done)


@pytest.mark.parametrize("rc,refused,said,more", [
    (95, ("signature", ["mesa"]), "doesn't have a valid signature. (mesa) Nothing was changed", {}),
    (95, ("made-up", []), "can't be undone safely. Nothing was changed", {}),
    (92, None, "changed since you looked", {}),
    (96, None, "couldn't be fetched", {}),
    (97, None, "Don't restart yet", {"restartReview": True}),
    (126, None, "Cancelled", {"cancelled": True}),
    (93, None, "don't restart before then", {"unknown": True}),
    (1, None, "Nothing was changed", {}),
])
def test_every_way_it_can_stop_is_said_in_words(m, rc, refused, said, more):
    m.answer, m.refused = rc, refused
    assert m.run_locked(["--undo=2:" + "a" * 64]) == 1
    done, errors = m.done()
    assert said in errors[-1] and not done["ok"] and done["undone"] == 0
    assert more.items() <= done.items()
    assert not any(w in errors[-1] for w in ("kuwai-", "pacman", "/", "exit"))


def test_an_undo_that_stopped_halfway_says_so(m):
    m.answer, m.lines = 1, ["(1/2) downgrading mesa..."]
    m.run_locked(["--undo=2:" + "a" * 64])
    done, errors = m.done()
    assert done["partial"] and "before you restart" in errors[-1]


def test_a_snapshot_is_only_mentioned_when_there_is_one(m, w, monkeypatch, tmp_path):
    real = open
    mounts = tmp_path / "mounts"
    mounts.write_text("/dev/x / btrfs rw 0 0\n")
    monkeypatch.setattr("builtins.open", lambda p, *a, **k: real(mounts if p == "/proc/self/mounts" else p, *a, **k))
    monkeypatch.setattr(os.path, "isfile", lambda p, _real=os.path.isfile: p == "/etc/snapper/configs/root" or _real(p))
    monkeypatch.setattr(m.shutil, "which", lambda n: "/usr/bin/" + n)
    plan = {"at": 1_798_000_000, "hooks": []}
    listing = "number,date\n1,2026-01-01 10:00:00\n"
    monkeypatch.setattr(m, "sh", lambda cmd, **kw: SimpleNamespace(stdout=listing, returncode=0))
    assert kuwai_undo.snapshot(m.tools(), plan) == ""
    listing += "42," + __import__("time").strftime("%Y-%m-%d %H:%M:%S", __import__("time").localtime(plan["at"] - 60)) + "\n"
    assert "number 42" in kuwai_undo.snapshot(m.tools(), plan)
    monkeypatch.setattr(m, "sh", lambda cmd, **kw: SimpleNamespace(stdout="", returncode=1))
    assert "Timeshift" in kuwai_undo.snapshot(m.tools(), {**plan, "hooks": ["00-timeshift-autosnap.hook"]})
    mounts.write_text("/dev/x / ext4 rw 0 0\n")
    assert kuwai_undo.snapshot(m.tools(), {**plan, "hooks": ["00-timeshift-autosnap.hook"]}) == ""


def test_the_cache_estimate_leaves_out_what_an_undo_needs(m, w):
    w.typical()
    assert kuwai_undo.spare(m.tools()) == ["-i", "firefox,mesa"]


def test_a_computer_with_its_own_updater_isnt_offered_one(m, w, monkeypatch):
    w.typical()
    monkeypatch.setattr(m, "platform", lambda: "omarchy")
    assert kuwai_undo.review(m.tools())["reason"] == "system"
