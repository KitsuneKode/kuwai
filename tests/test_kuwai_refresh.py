import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REFRESH = ROOT / "bin/kuwai-refresh"


def make_env(tmp_path):
    home = tmp_path / "home"
    cfg = home / ".config"
    cfg.mkdir(parents=True)
    return {
        "HOME": str(home),
        "XDG_CONFIG_HOME": str(cfg),
        "KUWAI_ROOT": str(ROOT),
        "PATH": "/usr/bin:/bin",
    }, cfg


def test_list_reports_missing_modified_and_matching_parts(tmp_path):
    env, cfg = make_env(tmp_path)
    mpv = cfg / "mpv/mpv.conf"
    mpv.parent.mkdir(parents=True)
    mpv.write_text("# mine\n", encoding="utf-8")
    kitty = cfg / "kitty/kuwai.conf"
    kitty.parent.mkdir(parents=True)
    kitty.write_bytes((ROOT / "home/.config/kitty/kuwai.conf").read_bytes())

    r = subprocess.run([sys.executable, str(REFRESH), "--list"], env=env, capture_output=True, text=True, check=True)
    assert "mpv" in r.stdout and "modified" in r.stdout
    assert "kitty" in r.stdout and "matches shipped" in r.stdout
    assert "hyprland" in r.stdout and "missing" in r.stdout


def test_diff_shows_difference_without_modifying_file(tmp_path):
    env, cfg = make_env(tmp_path)
    mpv = cfg / "mpv/mpv.conf"
    mpv.parent.mkdir(parents=True)
    mpv.write_text("custom-option=yes\n", encoding="utf-8")

    r = subprocess.run([sys.executable, str(REFRESH), "mpv", "--diff"], env=env, capture_output=True, text=True, check=True)
    assert "-custom-option=yes" in r.stdout
    assert mpv.read_text(encoding="utf-8") == "custom-option=yes\n"
    assert list(mpv.parent.glob("mpv.conf.bak-*")) == []


def test_refresh_shows_diff_keeps_dated_backup_and_restores_shipped(tmp_path):
    env, cfg = make_env(tmp_path)
    mpv = cfg / "mpv/mpv.conf"
    mpv.parent.mkdir(parents=True)
    mpv.write_text("custom-option=yes\n", encoding="utf-8")

    r = subprocess.run([sys.executable, str(REFRESH), "mpv", "--yes"], env=env, capture_output=True, text=True, check=True)
    assert "-custom-option=yes" in r.stdout
    assert "Kept your previous copy at" in r.stdout
    backups = list(mpv.parent.glob("mpv.conf.bak-*"))
    assert len(backups) == 1
    assert backups[0].read_text(encoding="utf-8") == "custom-option=yes\n"
    assert mpv.read_bytes() == (ROOT / "home/.config/mpv/mpv.conf").read_bytes()

    r2 = subprocess.run([sys.executable, str(REFRESH), "mpv", "--yes"], env=env, capture_output=True, text=True, check=True)
    assert "already matches" in r2.stdout
    assert len(list(mpv.parent.glob("mpv.conf.bak-*"))) == 1


def test_noninteractive_without_yes_refuses_and_unknown_part_exits_2(tmp_path):
    env, cfg = make_env(tmp_path)
    mpv = cfg / "mpv/mpv.conf"
    mpv.parent.mkdir(parents=True)
    mpv.write_text("custom-option=yes\n", encoding="utf-8")

    r = subprocess.run([sys.executable, str(REFRESH), "mpv"], env=env, input="", capture_output=True, text=True)
    assert r.returncode == 1 and "--yes" in r.stderr
    assert mpv.read_text(encoding="utf-8") == "custom-option=yes\n"

    bad = subprocess.run([sys.executable, str(REFRESH), "../etc/passwd"], env=env, capture_output=True, text=True)
    assert bad.returncode == 2
