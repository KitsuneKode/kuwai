"""A run says what happened, phase by phase: a half that worked is not reported as nothing."""
import importlib.machinery
import importlib.util
import json
from pathlib import Path
from types import SimpleNamespace

import pytest

ROOT = Path(__file__).resolve().parents[2]


@pytest.fixture
def m(tmp_path, monkeypatch):
    loader = importlib.machinery.SourceFileLoader("outcome_updater", str(ROOT / "bin/kuwai-update"))
    spec = importlib.util.spec_from_loader("outcome_updater", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    for name in ("LOG_DIR", "RUNTIME", "CACHE", "AUR_DIR"):
        monkeypatch.setattr(mod, name, str(tmp_path / name.lower()))
    monkeypatch.setattr(mod, "EVENTS", str(tmp_path / "events.jsonl"))
    monkeypatch.setattr(mod, "APPROVED", str(tmp_path / "approved.json"))
    monkeypatch.setattr(mod, "TRUSTED", str(tmp_path / "trusted.json"))
    monkeypatch.setattr(mod, "HELD", str(tmp_path / "held.json"))
    monkeypatch.setattr(mod.os, "statvfs", lambda p: SimpleNamespace(f_bavail=10 ** 9, f_frsize=4096))
    monkeypatch.setattr(mod, "sh", lambda cmd, **kw: SimpleNamespace(stdout="", returncode=0))
    monkeypatch.setattr(mod.shutil, "which", lambda x: None)
    monkeypatch.setattr(mod, "expected_plan", lambda hold=(): ["linux 7.3-1"])
    mod.calls = []

    class FakeRoot:
        def __init__(self, R):
            self.helper, self.p, self.prompts, self.transaction = True, True, 1, ["linux 7.3-1"]

        def open(self, binding=None):
            mod.opened = dict(binding or {})
            return 0

        def run(self, op, **kw):
            mod.calls.append(op)
            return mod.answers.get(op, 0)

        def close(self):
            pass
    monkeypatch.setattr(mod, "Root", FakeRoot)
    monkeypatch.setattr(mod, "helper_ok", lambda: True)

    def done():
        evs = [json.loads(l) for l in open(mod.EVENTS)]
        return [e for e in evs if e["e"] == "done"][-1], [e for e in evs if e["e"] == "error"]
    mod.done = done
    return mod


def test_upgrade_ok_then_deps_fail_is_partial_not_nothing(m):
    m.missing_deps = lambda d: (["meson"], [], True)
    m.clone = lambda pkg: ("/nowhere", "a" * 40)
    m.prepare_recipe = lambda d, pkg, head: d
    m.save(m.TRUSTED, ["fixture"])
    m.answers = {"deps": 1}
    assert m.run_locked(["--repo", "--aur", "fixture"]) == 1
    done, errors = m.done()
    assert m.calls == ["upgrade", "deps"], "upgrade and its build deps are separate, recorded steps"
    assert m.opened == {"upgrade": m.plan_token(["linux 7.3-1"]), "hold": [], "deps": ["meson"], "install": ["fixture"]}, \
        "the password prompt names the whole transaction the run may do, and no other"
    assert done["repo"] is True and done["deps"] is False and done["partial"] is True
    assert [p["id"] for p in done["phases"]] == ["repo", "deps"]
    assert done["phases"][0]["transaction"] == ["linux 7.3-1"]
    assert any(s["pkg"] == "fixture" for s in done["skipped"])
    assert "Arch packages are updated" in errors[-1]["msg"]
    assert not any("half-installed" in e["msg"] for e in errors)


def test_cache_is_pruned_only_when_asked(m):
    m.answers = {}
    m.run_locked(["--repo"])
    assert "clean-cache" not in m.calls
    m.calls.clear()
    m.run_locked(["--repo", "--prune-cache"])
    assert m.calls == ["upgrade", "clean-cache"]
    m.answers = {"clean-cache": 1}
    m.run_locked(["--repo", "--prune-cache"])
    done, _ = m.done()
    assert done["pruned"] is False and done["ok"] is True


def test_check_names_what_pacman_adds_beyond_the_list(m, tmp_path, monkeypatch):
    db = tmp_path / "db"
    (db / "sync").mkdir(parents=True)
    monkeypatch.setenv("CHECKUPDATES_DB", str(db))
    monkeypatch.setattr(m, "sh", lambda cmd, **kw: SimpleNamespace(returncode=0, stdout="linux 7.3-1\nnew-dep 1.0-1\n", stderr=""))
    assert m.resolved_extra({"linux"}) == [{"name": "new-dep", "new": "1.0-1"}]


def test_held_packages_are_left_alone(m, tmp_path, monkeypatch):
    monkeypatch.setattr(m, "HELD", str(tmp_path / "held.json"))
    m.save(m.HELD, {"linux-lts": {"version": "6.12-1", "at": 1}, "-bad": {}, "fixture": {"version": "1", "at": 1}})
    seen = []

    class Holding(m.Root):
        def __init__(self, R):
            self.helper, self.p, self.prompts, self.transaction = True, True, 1, []

        def run(self, op, **kw):
            seen.append((op, kw.get("hold")))
            return 0
    monkeypatch.setattr(m, "Root", Holding)
    m.answers = {}
    m.save(m.TRUSTED, ["fixture"])
    m.run_locked(["--repo", "--aur", "fixture"])
    assert seen[0] == ("upgrade", ["fixture", "linux-lts"]), "every update ignores what you hold, and nothing that isn't a name"
    done, _ = m.done()
    assert not done["built"], "a held AUR package isn't built"


def test_hold_remembers_the_version_you_had(m, tmp_path, monkeypatch):
    monkeypatch.setattr(m, "HELD", str(tmp_path / "held.json"))
    monkeypatch.setattr(m, "sh", lambda cmd, **kw: SimpleNamespace(stdout="linux-lts 6.12.9-1\n", returncode=0))
    assert m.hold("linux-lts", True)["linux-lts"]["version"] == "6.12.9-1"
    assert m.hold("linux-lts", False) == {}


def test_installing_and_removing_ride_one_prompt_after_the_update(m, monkeypatch):
    have = {"nano": "8.0-1"}
    monkeypatch.setattr(m, "installed_version", lambda name: have.get(name, ""))

    class Doing(m.Root):
        def __init__(self, R):
            self.helper, self.p, self.prompts, self.transaction = True, True, 1, []

        def open(self, binding=None):
            m.opened = dict(binding or {})
            return 0

        def run(self, op, **kw):
            m.calls.append((op, kw.get("pkgs")))
            if op == "add":
                have.update({p: "1-1" for p in kw["pkgs"]})
            if op == "remove":
                [have.pop(p, None) for p in kw["pkgs"]]
            return 0
    monkeypatch.setattr(m, "Root", Doing)
    assert m.run_locked(["--repo", "--add", "ripgrep", "--remove", "nano"]) == 0
    assert m.opened == {"upgrade": m.plan_token(["linux 7.3-1"]), "hold": [], "add": ["ripgrep"], "remove": ["nano"]}
    assert m.calls == [("upgrade", None), ("add", ["ripgrep"]), ("remove", ["nano"])], "installs come after the update, never before"
    done, _ = m.done()
    assert done["added"] == ["ripgrep"] and done["removed"] == ["nano"] and done["ok"] is True


def test_a_package_that_didnt_install_says_so(m, monkeypatch):
    monkeypatch.setattr(m, "installed_version", lambda name: "")
    m.answers = {"add": 1}
    assert m.run_locked(["--add", "ripgrep"]) == 1
    done, errors = m.done()
    assert done["added"] == [] and done["ok"] is False and "update first" in errors[-1]["msg"]


def test_a_repository_is_added_before_anything_else(m):
    key = "ab" * 20
    m.answers = {}
    assert m.run_locked(["--repo-add", "cider", "https://repo.example.org/$arch", key, "--repo"]) == 0
    assert m.calls[:2] == ["repo", "upgrade"]
    assert m.opened["repo"] == {"name": "cider", "server": "https://repo.example.org/$arch", "key": key.upper()}
    assert m.prompt_args({"repo": m.opened["repo"]}) == ["repo=cider", "server=https://repo.example.org/$arch", f"key={key.upper()}"]
    with pytest.raises(SystemExit):
        m.new_repo(["cider", "http://plain.example/", key])


def test_both_halves_agree_on_what_a_repository_is(m):
    loader = importlib.machinery.SourceFileLoader("outcome_root", str(ROOT / "bin/kuwai-update-root"))
    spec = importlib.util.spec_from_loader("outcome_root", loader)
    root = importlib.util.module_from_spec(spec)
    loader.exec_module(root)
    for name in ("REPO_NAME", "SERVER", "KEY"):
        assert getattr(m, name).pattern == getattr(root, name).pattern, name


def test_a_terminal_follows_the_job_to_its_end(m, capsys, monkeypatch):
    events = [{"e": "plan", "repo": False}, {"e": "phase", "id": "add", "label": "Installing ripgrep"},
              {"e": "log", "line": "(1/1) installing ripgrep"},
              {"e": "done", "ok": True, "added": ["ripgrep"], "skipped": [{"pkg": "x", "why": "not reviewed"}]}]
    with open(m.EVENTS, "w") as f:
        f.write("".join(json.dumps(e) + "\n" for e in events))
    assert m.follow(wait=0) == 0
    assert capsys.readouterr().out.splitlines() == ["→ Installing ripgrep", "  (1/1) installing ripgrep",
                                                    "Installed: ripgrep", "· x: not reviewed", "Done."]
    with open(m.EVENTS, "w") as f:
        f.write(json.dumps(events[1]) + "\n")
    monkeypatch.setattr(m, "update_running", lambda: False)
    assert m.follow(wait=0) == 1, "a job that ended without its done is no success"


def test_services_distinguish_existing_new_and_recovered(m, monkeypatch):
    snapshots = iter(["old.service loaded failed\nfixed.service loaded failed",
                      "old.service loaded failed\nproton.VPN.service loaded failed"])
    def query(command, **kw):
        assert kw["timeout"] <= 5
        if command[0] == "systemctl":
            return SimpleNamespace(returncode=0, stdout=next(snapshots))
        assert command[0] == "journalctl"
        return SimpleNamespace(returncode=0, stdout="Unable to find kernel headers" if "--unit=proton.VPN.service" in command else "")
    monkeypatch.setattr(m, "sh", query)
    result = {"ok": True, "restart": True}
    m.failure_report(result, m.failed_services())
    assert result["failedUnits"] == ["proton.VPN.service", "old.service"]
    assert result["newFailedUnits"] == ["proton.VPN.service"]
    assert result["missingHeaderUnits"] == ["proton.VPN.service"]
    assert result["ok"]


def test_missing_service_snapshot_never_implies_success_or_attribution(m, monkeypatch):
    monkeypatch.setattr(m, "sh", lambda *a, **k: SimpleNamespace(returncode=1, stdout=""))
    assert m.failed_services() is None
    result = {}
    m.failure_report(result, None)
    assert result == {"serviceCheckUnavailable": True}
    monkeypatch.setattr(m, "sh", lambda *a, **k: SimpleNamespace(returncode=0, stdout="a.service loaded failed\n"))
    result = {}
    m.failure_report(result, None)
    assert "newFailedUnits" not in result and result["failedUnits"] == ["a.service"]


@pytest.mark.parametrize("orphans,plan,expected", [
    ("sample", "sample", ["sample"]),
    ("sample", "sample\nchild", []),
    ("other", "sample", []),
    ("sample", "", []),
])
def test_unused_review_refuses_changed_or_recursive_removal(m, monkeypatch, orphans, plan, expected):
    def query(cmd, **kw):
        if cmd == ["pacman", "-Qtdq"]:
            return SimpleNamespace(returncode=0, stdout=orphans)
        assert "--print" in cmd and cmd[-2:] == ["--", "sample"] and orphans == "sample"
        return SimpleNamespace(returncode=0, stdout=plan)
    monkeypatch.setattr(m, "sh", query)
    assert m.single_orphan("sample") == expected


def test_lock_between_review_and_start_only_blocks_package_jobs(m, monkeypatch, capsys):
    monkeypatch.setattr(m, "package_busy", lambda: True)
    monkeypatch.setattr(m, "sh", lambda cmd, **kw: SimpleNamespace(returncode=int("is-active" in cmd)))
    assert m.main(["start", "--repo"]) == 1
    assert json.loads(capsys.readouterr().out)["locked"]
    assert m.main(["start", "--flatpak", "user:app/org.example.App/x86_64/stable"]) == 0
    assert json.loads(capsys.readouterr().out)["started"]


def test_voice_copy_only_flags_a_different_executable(m, tmp_path, monkeypatch):
    local = tmp_path / "voxtype"
    local.write_text("custom")
    monkeypatch.setattr(m.shutil, "which", lambda name: str(local))
    assert m.voice_override("voxtype-bin")
    assert not m.voice_override("browser")
    monkeypatch.setattr(m.shutil, "which", lambda name: "/usr/bin/" + name)
    assert not m.voice_override("voxtype-git")


def test_interruption_survives_losing_the_runtime_directory(m, monkeypatch):
    monkeypatch.setattr(m, "update_running", lambda: False)
    job = m.Run()
    job.emit(e="plan", repo=True)
    Path(m.EVENTS).unlink()
    assert m.interrupted()
    job.emit(e="done", ok=True)
    assert not m.interrupted()


def test_local_preflight_rechecks_the_installer_without_a_package_or_network_call(m, monkeypatch, capsys):
    monkeypatch.setattr(m, "sh", lambda *args, **kwargs: pytest.fail("not a local check"))
    monkeypatch.setattr(m, "helper_state", lambda: {"state": "stale", "trust": "mismatch"})
    monkeypatch.setattr(m, "package_busy", lambda: True)
    assert m.main(["preflight"]) == 0
    status = json.loads(capsys.readouterr().out)
    assert status["locked"] and status["helper"]["trust"] == "mismatch"


def test_flatpak_partial_check_preserves_one_installation_and_reports_the_other(m, monkeypatch):
    monkeypatch.setattr(m.shutil, "which", lambda name: "fixture")
    def fake(cmd, **kwargs):
        target = "app/org.example.App/x86_64/stable"
        if "--system" in cmd:
            return SimpleNamespace(returncode=1, stdout="", stderr="/secret")
        if "remote-ls" in cmd:
            return SimpleNamespace(returncode=0, stdout=target+"\torg.example.App\t2\tremote")
        return SimpleNamespace(returncode=0, stdout="org.example.App/x86_64/stable\tExample\t1")
    monkeypatch.setattr(m, "sh", fake)
    rows, failed = m.flatpak_updates()
    assert failed and [r["name"] for r in rows] == ["Example"]


def test_cancel_and_authorization_failure_are_different(m, monkeypatch):
    monkeypatch.setattr(m, "agent_missing", lambda: False)
    assert "Cancelled" in m.cancelled_msg(rc=126)
    assert "permission" in m.cancelled_msg(rc=127)
    assert "Cancelled" not in m.cancelled_msg(rc=127)
