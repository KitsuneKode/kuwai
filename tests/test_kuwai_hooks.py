import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HOOK = ROOT / "bin/kuwai-hook"


def make_env(tmp_path):
    home = tmp_path / "home"
    cfg = home / ".config"
    cfg.mkdir(parents=True)
    return {"HOME": str(home), "XDG_CONFIG_HOME": str(cfg), "PATH": "/usr/bin:/bin"}, cfg


def test_hook_init_creates_all_four_folders_with_commented_samples(tmp_path):
    env, cfg = make_env(tmp_path)
    r = subprocess.run([sys.executable, str(HOOK), "init"], env=env, capture_output=True, text=True, check=True)
    assert "created" in r.stdout
    for event in ("look-changed", "post-update", "battery-low", "post-login"):
        sample = cfg / f"kuwai/custom/hooks/{event}.d/00-example.sample"
        assert sample.is_file()
        assert not os.access(sample, os.X_OK)
        text = sample.read_text(encoding="utf-8")
        assert "#" in text and "00-example.sample" in text

    r2 = subprocess.run([sys.executable, str(HOOK), "init"], env=env, capture_output=True, text=True, check=True)
    assert "already exist" in r2.stdout


def test_hook_run_executes_only_regular_executable_non_sample_scripts(tmp_path):
    env, cfg = make_env(tmp_path)
    subprocess.run([sys.executable, str(HOOK), "init"], env=env, check=True, capture_output=True)
    d = cfg / "kuwai/custom/hooks/battery-low.d"
    out = tmp_path / "ran.log"

    good = d / "10-log.sh"
    good.write_text(
        f'#!/bin/sh\necho "$KUWAI_HOOK_EVENT:$KUWAI_BATTERY_PCT:$KUWAI_BATTERY_LEVEL" >> "{out}"\n',
        encoding="utf-8",
    )
    good.chmod(0o755)

    sample = d / "20-skip.sample"
    sample.write_text(f'#!/bin/sh\necho "sample" >> "{out}"\n', encoding="utf-8")
    sample.chmod(0o755)

    non_exec = d / "30-noexec.sh"
    non_exec.write_text(f'#!/bin/sh\necho "noexec" >> "{out}"\n', encoding="utf-8")
    non_exec.chmod(0o644)

    target = tmp_path / "outside.sh"
    target.write_text(f'#!/bin/sh\necho "symlink" >> "{out}"\n', encoding="utf-8")
    target.chmod(0o755)
    (d / "40-link.sh").symlink_to(target)

    r = subprocess.run(
        [sys.executable, str(HOOK), "run", "battery-low", "KUWAI_BATTERY_PCT=9", "KUWAI_BATTERY_LEVEL=low", "PATH=/bad"],
        env=env,
        capture_output=True,
        text=True,
        check=True,
    )
    assert r.stderr == ""
    assert out.read_text(encoding="utf-8").splitlines() == ["battery-low:9:low"]

    listing = json.loads(subprocess.run([sys.executable, str(HOOK), "list", "--json"], env=env, capture_output=True, text=True, check=True).stdout)
    assert listing["battery-low"]["hooks"] == ["10-log.sh"]


def test_unknown_hook_event_returns_2(tmp_path):
    env, _ = make_env(tmp_path)
    r = subprocess.run([sys.executable, str(HOOK), "run", "not-a-hook"], env=env, capture_output=True, text=True)
    assert r.returncode == 2
