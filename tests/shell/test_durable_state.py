from pathlib import Path
import re

SHELL = Path(__file__).resolve().parents[2] / "shell" / "services"


def test_state_writers_request_atomic_publication():
    for name, ids in {
        "Alarms": ["store"], "Reminders": ["store"],
        "Island": ["usesFile"], "Moments": ["toldFile", "hello"],
    }.items():
        source = (SHELL / f"{name}.qml").read_text()
        for writer in ids:
            assert re.search(rf"FileView\s*\{{\s*id: {writer}\b[^{{}}]*atomicWrites: true", source), (name, writer)


def test_count_saves_leave_link_targets_alone(tmp_path):
    import json
    import subprocess
    import sys

    root = SHELL.parents[1]
    home = tmp_path / "kuwai"
    home.mkdir()
    other = tmp_path / "other"
    other.write_text("keep")
    panels = home / "panels.json"
    launcher = home / "launcher.json"
    panels.symlink_to(other)
    command = [sys.executable, "-S", root / "lib/kuwai_counts.py"]
    env = {"XDG_STATE_HOME": str(tmp_path), "HOME": str(tmp_path)}
    payload = {"panels": {"weeks": {"1": {"calendar": 1}}}, "launcher": {"counts": {"app": {"n": 1}}}}
    subprocess.run(command, env=env, input=json.dumps(payload), text=True, check=True, timeout=5)
    assert panels.is_symlink() and other.read_text() == "keep"
    assert json.loads(launcher.read_text()) == payload["launcher"]
    assert launcher.stat().st_mode & 0o777 == 0o600
    panels.unlink()
    launcher.unlink()
    launcher.symlink_to(other)
    subprocess.run(command, env=env, input=json.dumps(payload), text=True, check=True, timeout=5)
    assert launcher.is_symlink() and other.read_text() == "keep"
    assert json.loads(panels.read_text()) == payload["panels"]
