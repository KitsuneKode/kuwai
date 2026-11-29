"""bin/kuwai-dictating: a dictation counts only while its state is fresh and its daemon is alive (Escape and the idle lock ask it)."""
import os
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def run(tmp_path, state, age=0, pid=None, unit_active=False, max_secs=None):
    rt = tmp_path / "run"
    (rt / "voxtype").mkdir(parents=True, exist_ok=True)
    f = rt / "voxtype/state"
    f.write_text(state + "\n")
    t = time.time() - age
    os.utime(f, (t, t))
    if pid is not None:
        (rt / "voxtype/pid").write_text(f"{pid}\n")
    cfg = tmp_path / "config"
    if max_secs is not None:
        (cfg / "voxtype").mkdir(parents=True, exist_ok=True)
        (cfg / "voxtype/config.toml").write_text(f"[audio]\nmax_duration_secs = {max_secs}  # note\n")
    bin_ = tmp_path / "bin"
    bin_.mkdir(exist_ok=True)
    (bin_ / "systemctl").write_text("#!/bin/sh\nexit %d\n" % (0 if unit_active else 3))
    (bin_ / "systemctl").chmod(0o755)
    env = dict(os.environ, XDG_RUNTIME_DIR=str(rt), XDG_CONFIG_HOME=str(cfg), PATH=f"{bin_}:{os.environ['PATH']}")
    return subprocess.run([str(ROOT / "bin/kuwai-dictating")], env=env).returncode


def test_a_fresh_take_with_its_daemon_running_counts(tmp_path):
    assert run(tmp_path, "recording", unit_active=True) == 0
    assert run(tmp_path, "transcribing", unit_active=True) == 0


def test_idle_never_counts(tmp_path):
    assert run(tmp_path, "idle", unit_active=True) == 1


def test_a_dead_daemon_leaves_a_state_that_does_not_count(tmp_path):
    assert run(tmp_path, "recording", pid=999999999, unit_active=False) == 1


def test_a_state_older_than_the_longest_take_does_not_count(tmp_path):
    assert run(tmp_path, "recording", age=961, unit_active=True) == 1
    assert run(tmp_path, "recording", age=959, unit_active=True) == 0


def test_the_longest_take_is_voxtypes_own(tmp_path):
    assert run(tmp_path, "streaming", age=200, unit_active=True, max_secs=120) == 1
    assert run(tmp_path, "streaming", age=170, unit_active=True, max_secs=120) == 0


def test_a_daemon_run_outside_systemd_counts_by_its_pid(tmp_path):
    exe = tmp_path / "voxtype"
    exe.symlink_to("/usr/bin/sleep")
    p = subprocess.Popen([str(exe), "5"])
    try:
        time.sleep(0.1)
        assert run(tmp_path, "recording", pid=p.pid, unit_active=False) == 0
    finally:
        p.kill()
