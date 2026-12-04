"""The hyprlock fallback brings its own config only when the user has none, so it locks on a machine without HyDE's (Omarchy 4.6, plain Arch)."""
import os
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def start(tmp_path, own_config):
    bin_ = tmp_path / "bin"
    bin_.mkdir()
    args = tmp_path / "args"
    (bin_ / "hyprlock").write_text(f'#!/bin/sh\necho "$@" > {args}\necho onLockLocked\nsleep 5\n')
    (bin_ / "pidof").write_text("#!/bin/sh\nexit 1\n")
    for f in bin_.iterdir():
        f.chmod(0o755)
    home = tmp_path / "home"
    (home / ".config/hypr").mkdir(parents=True)
    if own_config:
        (home / ".config/hypr/hyprlock.conf").write_text("general {}\n")
    run = tmp_path / "run"
    run.mkdir(mode=0o700)
    env = dict(os.environ, PATH=f"{bin_}:{os.environ['PATH']}", HOME=str(home), XDG_RUNTIME_DIR=str(run))
    env.pop("XDG_CONFIG_HOME", None)
    subprocess.run(["bash", "-c", f". {ROOT}/lib/fallback-lock.sh && fallback_lock_start"], env=env, check=True, timeout=10)
    for _ in range(100):
        if args.exists() and args.read_text():
            break
        time.sleep(0.05)
    confirmed = subprocess.run(["bash", "-c", f". {ROOT}/lib/fallback-lock.sh && fallback_lock_confirmed"], env=env, timeout=10).returncode == 0
    pid = (run / "kuwai/hyprlock.pid").read_text().strip()
    subprocess.run(["kill", pid], check=False)
    return args.read_text().split(), confirmed


def test_without_a_config_it_brings_kuwais(tmp_path):
    args, confirmed = start(tmp_path, own_config=False)
    assert args == ["-c", str(ROOT / "lib/hyprlock.conf")]
    assert confirmed


def test_your_config_wins(tmp_path):
    args, confirmed = start(tmp_path, own_config=True)
    assert args == []
    assert confirmed


def test_the_shipped_config_has_a_password_field():
    conf = (ROOT / "lib/hyprlock.conf").read_text()
    assert "input-field {" in conf and "background {" in conf


def ctl_lock(tmp_path, hyprlock_up):
    bin_ = tmp_path / "bin"
    bin_.mkdir()
    calls = tmp_path / "qs-calls"
    (bin_ / "hyprlock").write_text("#!/bin/sh\necho onLockLocked\nsleep 30\n")
    (bin_ / "qs").write_text(f'#!/bin/sh\necho "$*" >> {calls}\ncase "$*" in *"call lock state"*) echo locked ;; esac\nexit 0\n')
    for f in bin_.iterdir():
        f.chmod(0o755)
    home = tmp_path / "home"
    home.mkdir()
    run = tmp_path / "run"
    run.mkdir(mode=0o700)
    env = {"PATH": f"{bin_}:/usr/bin:/bin", "HOME": str(home), "XDG_RUNTIME_DIR": str(run),
           "XDG_DATA_HOME": str(home / "data"), "XDG_CONFIG_HOME": str(home / "config")}
    pid = None
    if hyprlock_up:
        subprocess.run(["bash", "-c", f". {ROOT}/lib/fallback-lock.sh && fallback_lock_start"], env=env, check=True, timeout=10)
        for _ in range(100):
            if subprocess.run(["bash", "-c", f". {ROOT}/lib/fallback-lock.sh && fallback_lock_confirmed"], env=env, timeout=10).returncode == 0:
                break
            time.sleep(0.05)
        pid = (run / "kuwai/hyprlock.pid").read_text().strip()
    try:
        p = subprocess.run([str(ROOT / "bin/kuwai-ctl"), "lock", "--wait"], env=env, capture_output=True, text=True, timeout=30)
    finally:
        if pid:
            subprocess.run(["kill", pid], check=False)
    return p.returncode, calls.read_text() if calls.exists() else ""


def test_a_lock_hyprlock_already_holds_is_not_asked_of_the_shell(tmp_path):
    code, calls = ctl_lock(tmp_path, hyprlock_up=True)
    assert code == 0
    assert "call lock lock" not in calls, "asking the shell made it try, fail and stand down again every 21 s"


def test_without_hyprlock_the_shell_locks(tmp_path):
    code, calls = ctl_lock(tmp_path, hyprlock_up=False)
    assert code == 0
    assert "call lock lock" in calls


def test_the_fallback_lock_lives_in_its_own_scope_so_no_restart_kills_it(tmp_path):
    bin_ = tmp_path / "bin"
    bin_.mkdir()
    runs = tmp_path / "scopes"
    (bin_ / "hyprlock").write_text("#!/bin/sh\necho onLockLocked\nsleep 30\n")
    (bin_ / "pidof").write_text("#!/bin/sh\nexit 1\n")
    (bin_ / "systemd-run").write_text(f'#!/bin/bash\necho "$*" >> {runs}\nwhile [ "$1" != -- ]; do shift; done; shift\nexec "$@"\n')
    for f in bin_.iterdir():
        f.chmod(0o755)
    home = tmp_path / "home"
    home.mkdir()
    run = tmp_path / "run"
    run.mkdir(mode=0o700)
    env = {"PATH": f"{bin_}:/usr/bin:/bin", "HOME": str(home), "XDG_RUNTIME_DIR": str(run)}
    subprocess.run(["bash", "-c", f". {ROOT}/lib/fallback-lock.sh && fallback_lock_start"], env=env, check=True, timeout=10)
    for _ in range(100):
        if (run / "kuwai/hyprlock.pid").exists():
            break
        time.sleep(0.05)
    subprocess.run(["kill", (run / "kuwai/hyprlock.pid").read_text().strip()], check=False)
    scopes = runs.read_text().splitlines()
    assert any("--scope" in s and "setsid -f sh -c" in s for s in scopes), scopes
