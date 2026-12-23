import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]


def make_exec(path, body):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("#!/bin/sh\n" + body + "\n", encoding="utf-8")
    path.chmod(0o755)


def make_env(tmp_path, *, with_release=False):
    home = tmp_path / "home"
    cfg = home / ".config"
    state = home / ".local/state"
    sysroot = tmp_path / "sysroot"
    stub_bin = tmp_path / "stubs"
    for d in (cfg, state, sysroot, stub_bin):
        d.mkdir(parents=True, exist_ok=True)

    app = tmp_path / "app"
    (app / "bin").mkdir(parents=True)
    (app / "lib").mkdir(parents=True)
    shutil.copy2(ROOT / "bin/kuwai-post-setup", app / "bin/kuwai-post-setup")
    shutil.copy2(ROOT / "bin/kuwai-ctl", app / "bin/kuwai-ctl")
    shutil.copy2(ROOT / "lib/hyde.sh", app / "lib/hyde.sh")
    (app / "lib/platform.sh").write_text("kuwai_platform() { echo arch; }\n", encoding="utf-8")

    calls = tmp_path / "calls.log"
    make_exec(
        app / "bin/kuwai-ctl-spy",
        f'echo "ctl $*" >> "{calls}"\n'
        'if [ "$1" = collect ] && [ "$2" = feeds ] && [ "$3" = on ]; then\n'
        '  mkdir -p "$XDG_CONFIG_HOME/kuwai"\n'
        '  echo "feeds=on" >> "$XDG_CONFIG_HOME/kuwai/collect.conf"\n'
        'fi\nexit 0\n',
    )
    make_exec(
        app / "bin/kuwai-look",
        f'echo "look $*" >> "{calls}"\n'
        'mkdir -p "$XDG_STATE_HOME/kuwai"\n'
        'touch "$XDG_STATE_HOME/kuwai/wallpaper"\n'
        'exit 0\n',
    )
    make_exec(app / "bin/kuwai-setup", f'echo "release-setup $*" >> "{calls}"\nexit 0\n')
    make_exec(app / "bin/kuwai-feeds", f'echo "feeds $*" >> "{calls}"\nexit 0\n')

    if with_release:
        rel = sysroot / "usr/local/lib/kuwai/current"
        make_exec(
            rel / "greeter/install",
            f'echo "greeter $*" >> "{calls}"\n'
            f'mkdir -p "{sysroot}/var/lib/kuwai-greeter"\n'
            f'touch "{sysroot}/var/lib/kuwai-greeter/manifest.json"\n',
        )
        make_exec(
            rel / "system/tune/install",
            f'if [ "$1" = --list ]; then\n'
            f'  if [ -f "{tmp_path}/tuned" ]; then\n'
            f'    echo "sysctl applies installed"\n'
            f'    echo "zswap applies installed"\n'
            f'    echo "zram applies -"\n'
            f'  else\n'
            f'    echo "sysctl applies -"\n'
            f'    echo "zswap applies -"\n'
            f'  fi\n'
            f'  exit 0\n'
            f'fi\n'
            f'echo "tune $*" >> "{calls}"\n'
            f'touch "{tmp_path}/tuned"\n',
        )

    env = {
        "PATH": f"{stub_bin}:/usr/bin:/bin",
        "HOME": str(home),
        "XDG_CONFIG_HOME": str(cfg),
        "XDG_STATE_HOME": str(state),
        "KUWAI_SYSROOT": str(sysroot),
    }
    return app, env, calls


def test_status_reports_missing_release_and_skips_nothing_done(tmp_path):
    app, env, _ = make_env(tmp_path, with_release=False)
    r = subprocess.run([sys.executable, str(app / "bin/kuwai-post-setup"), "--json"], env=env, capture_output=True, text=True, check=True)
    steps = {s["id"]: s for s in json.loads(r.stdout)["steps"]}
    assert steps["login-screen"]["state"] == "unavailable"
    assert "kuwai setup --system" in steps["login-screen"]["reason"]
    assert steps["login-screen"]["needs_root"] is True
    assert steps["system-tuning"]["state"] == "unavailable"
    assert steps["feeds"]["state"] == "pending" and steps["feeds"]["needs_root"] is False
    assert steps["wallpaper"]["state"] == "pending" and steps["wallpaper"]["needs_root"] is False


def test_yes_runs_all_pending_steps_announces_root_and_second_run_skips(tmp_path):
    app, env, calls = make_env(tmp_path, with_release=True)
    ctl = app / "bin/kuwai-ctl"
    ctl.unlink()
    (app / "bin/kuwai-ctl-spy").rename(ctl)

    r1 = subprocess.run([sys.executable, str(app / "bin/kuwai-post-setup"), "--yes"], env=env, capture_output=True, text=True)
    assert r1.returncode == 0, r1.stderr
    assert "Administrator password (sudo)" in r1.stdout
    assert "No administrator password needed" in r1.stdout
    ran = calls.read_text().splitlines()
    assert any(line.startswith("greeter") for line in ran)
    assert any(line.startswith("tune") for line in ran)
    assert "ctl collect feeds on" in ran
    assert "look theme kuwai-night" in ran

    calls.write_text("")
    r2 = subprocess.run([sys.executable, str(app / "bin/kuwai-post-setup"), "--yes"], env=env, capture_output=True, text=True)
    assert r2.returncode == 0, r2.stderr
    assert calls.read_text() == ""
    assert "already" in r2.stdout


def test_dry_run_and_noninteractive_change_nothing(tmp_path):
    app, env, calls = make_env(tmp_path, with_release=True)
    r = subprocess.run([sys.executable, str(app / "bin/kuwai-post-setup"), "--dry-run"], env=env, capture_output=True, text=True)
    assert r.returncode == 0 and "would run:" in r.stdout
    assert not calls.exists()

    r2 = subprocess.run([sys.executable, str(app / "bin/kuwai-post-setup")], env=env, input="", capture_output=True, text=True)
    assert r2.returncode == 0 and "Skipped" in r2.stdout
    assert not calls.exists()


def test_kuwai_ctl_routes_release_flags_to_kuwai_setup_and_plain_to_post_setup(tmp_path):
    app, env, calls = make_env(tmp_path, with_release=False)
    r_sys = subprocess.run([str(app / "bin/kuwai-ctl"), "setup", "--system"], env=env, capture_output=True, text=True)
    assert r_sys.returncode == 0, r_sys.stderr
    assert calls.read_text().strip() == "release-setup --system"

    r_post = subprocess.run([str(app / "bin/kuwai-ctl"), "setup", "--json"], env=env, capture_output=True, text=True)
    assert r_post.returncode == 0, r_post.stderr
    assert len(json.loads(r_post.stdout)["steps"]) == 4


def test_unknown_only_step_exits_2(tmp_path):
    app, env, _ = make_env(tmp_path, with_release=False)
    r = subprocess.run([sys.executable, str(app / "bin/kuwai-post-setup"), "--only", "bogus"], env=env, capture_output=True, text=True)
    assert r.returncode == 2 and "unknown step" in r.stderr
