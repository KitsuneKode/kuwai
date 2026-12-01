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
