"""bin/kuwai-quit (Super+Delete): quits Hyprland only when no kuwai shell is there to ask first."""
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]


def press(tmp_path, processes="", unit="inactive", hyprshutdown=False):
    log = tmp_path / "log"
    bin_ = tmp_path / "bin"
    bin_.mkdir()
    fakes = {"pgrep": f"printf '%s' '{processes}'", "systemctl": f"echo {unit}", "hyprctl": f'echo "hyprctl $*" >> {log}'}
    if hyprshutdown:
        fakes["hyprshutdown"] = f"echo hyprshutdown >> {log}"
    for name, body in fakes.items():
        (bin_ / name).write_text(f"#!/bin/sh\n{body}\n")
        (bin_ / name).chmod(0o755)
    for name in ("grep", "timeout", "sh", "bash", "env"):
        (bin_ / name).symlink_to(f"/usr/bin/{name}")
    out = subprocess.run([str(ROOT / "bin/kuwai-quit")], env={"PATH": str(bin_), "HOME": str(tmp_path)}, timeout=20)
    assert out.returncode == 0
    return log.read_text().strip() if log.exists() else ""


@pytest.mark.parametrize("processes, unit", [
    ("41 qs -p /home/a/.local/share/kuwai/shell\n", "inactive"),
    ("41 qs -p /home/a/my rice/shell -d\n", "inactive"),
    ("", "active"), ("", "activating"), ("", "deactivating"),
])
def test_with_a_shell_it_leaves_the_question_to_the_power_menu(tmp_path, processes, unit):
    assert press(tmp_path, processes, unit) == ""


@pytest.mark.parametrize("processes, unit", [
    ("", "inactive"), ("", "failed"), ("", ""),
    ("41 qs -p /home/a/.local/share/kuwai/shell-saver\n42 qs -p /home/a/.config/other\n", "inactive"),
])
def test_without_one_it_quits(tmp_path, processes, unit):
    assert press(tmp_path, processes, unit) == "hyprctl dispatch hl.dsp.exit()"


def test_it_asks_apps_to_close_where_hyprshutdown_is_installed(tmp_path):
    assert press(tmp_path, hyprshutdown=True) == "hyprshutdown"
