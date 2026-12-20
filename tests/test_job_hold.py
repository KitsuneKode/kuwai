import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys

import pytest

ROOT = Path(__file__).resolve().parents[1]
MODULE = ROOT / "lib/kuwai_job_hold.py"
spec = importlib.util.spec_from_file_location("jobhold", MODULE)
hold = importlib.util.module_from_spec(spec)
spec.loader.exec_module(hold)


def test_dead_pid_and_reused_pid_cannot_leave_a_hold():
    proc = subprocess.Popen(["sleep", "10"], env={"PATH": "/usr/bin"})
    try:
        stamp = hold.identity(proc.pid)
        assert hold.watch(proc.pid, str(int(stamp) + 1)) == 1
        with subprocess.Popen([sys.executable, "-I", str(MODULE), "watch", str(proc.pid), stamp],
                              stdout=subprocess.PIPE, text=True, env={"PATH": "/usr/bin"}) as watcher:
            assert watcher.stdout.readline().strip() == "alive"
            proc.kill()
            proc.wait(timeout=3)
            assert watcher.wait(timeout=3) == 0
        with pytest.raises((OSError, ValueError)):
            hold.identity(proc.pid)
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait()


def test_automatic_request_ignores_headless_and_private_test_sessions(monkeypatch):
    monkeypatch.setenv("XDG_RUNTIME_DIR", "/run/test")
    monkeypatch.setenv("WAYLAND_DISPLAY", "wayland-0")
    monkeypatch.setenv("HYPRLAND_INSTANCE_SIGNATURE", "isolated")
    monkeypatch.setattr(hold.subprocess, "run", lambda *_a, **_k: pytest.fail("unexpected session call"))
    assert not hold.track("tests")
    monkeypatch.setenv("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")
    monkeypatch.delenv("WAYLAND_DISPLAY")
    assert not hold.track("release")


def test_task_arguments_do_not_reach_the_idle_service(monkeypatch):
    monkeypatch.setenv("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")
    monkeypatch.setenv("WAYLAND_DISPLAY", "wayland-0")
    monkeypatch.setenv("HYPRLAND_INSTANCE_SIGNATURE", "fixture")
    calls = []
    def ipc(argv, **kwargs):
        calls.append(argv)
        assert kwargs["timeout"] <= 2
        return subprocess.CompletedProcess(argv, 0, b"true\n")
    monkeypatch.setattr(hold.subprocess, "run", ipc)
    class Replaced(Exception):
        pass
    cmd = ["tool", "--name", "literal value; $(echo test)"]
    def run(name, argv):
        assert argv == cmd and name == cmd[0]
        raise Replaced
    monkeypatch.setattr(hold.os, "execvp", run)
    with pytest.raises(Replaced):
        hold.main(["run", "--", *cmd])
    assert len(calls) == 1
    assert calls[0][-5:] == ["caffeine", "track", "command", str(os.getpid()), hold.identity(os.getpid())]
    assert cmd[-1] not in repr(calls)


def test_job_policy_is_validated_and_preserves_other_keys(tmp_path):
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "XDG_CONFIG_HOME": str(tmp_path / "config")}
    cfg = tmp_path / "config/kuwai/settings.json"
    cfg.parent.mkdir(parents=True)
    cfg.write_text('{"quietPills":true}')
    for policy in ("tests", "work", "manual", "forever"):
        r = subprocess.run([str(ROOT / "bin/kuwai"), "caffeine", "jobs", policy],
                           capture_output=True, env=env, timeout=5)
        data = json.loads(cfg.read_text())
        assert r.returncode == (2 if policy == "forever" else 0)
        assert data["quietPills"] is True
        assert data.get("idleJobHold", "manual") == ("manual" if policy == "forever" else policy)
