from __future__ import annotations

import os
import stat
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def test_kuwai_reaper_wrapper_forwards_to_resolved_binary(tmp_path):
    fake_root = tmp_path / "reaper"
    bin_dir = fake_root / "bin"
    bin_dir.mkdir(parents=True)
    fake_reaper = bin_dir / "reaper"
    fake_reaper.write_text("#!/usr/bin/env bash\nprintf 'ARGS:%s\\n' \"$*\"\n", encoding="utf-8")
    fake_reaper.chmod(fake_reaper.stat().st_mode | stat.S_IXUSR)

    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "KUWAI_REAPER_DIR": str(fake_root)}
    res = subprocess.run(
        [str(ROOT / "bin/kuwai-reaper"), "click", "left"],
        env=env,
        capture_output=True,
        text=True,
        timeout=5,
    )
    assert res.returncode == 0, res.stderr
    assert res.stdout.strip() == "ARGS:click left"


def test_reaper_desktop_and_systemd_unit_exist():
    desktop = (ROOT / "system/reaper.desktop").read_text(encoding="utf-8")
    assert "Exec=kuwai-launch -- kuwai-reaper studio" in desktop
    assert "StartupWMClass=dev.kuwai.reaper" in desktop

    unit = (ROOT / "systemd/reaper-bridge.service").read_text(encoding="utf-8")
    assert "kuwai-reaper bridge-fg" in unit

    rules = (ROOT / "hypr/kuwai/rules.lua").read_text(encoding="utf-8")
    assert 'namespace = "^reaper-(pill|toast|pin|pins-tray|annotate|scroll)$"' in rules
    assert 'name = "reaper-annotate-win"' in rules
    assert 'name = "reaper-freeze"' in rules

    binds = (ROOT / "hypr/kuwai/binds.lua").read_text(encoding="utf-8")
    assert 'bind(S .. " + SHIFT + K"' in binds
    assert 'bind(S .. " + CTRL + K", "Reaper:' in binds
    assert 'bind(S .. " + CTRL + SHIFT + K"' in binds
    assert 'bind(S .. " + ALT + K"' in binds

    system = (ROOT / "hypr/kuwai/system.lua").read_text(encoding="utf-8")
    assert "/reaper-overlay" in system
    assert "target/debug" not in system
    assert "reaper_capture" not in system
