import os
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]


@pytest.mark.parametrize("next_session_started", [False, True])
def test_only_the_session_that_owns_the_manager_environment_can_stop_its_units(tmp_path, next_session_started):
    fake = tmp_path / "bin"
    fake.mkdir()
    trace = tmp_path / "trace"
    systemctl = fake / "systemctl"
    systemctl.write_text(
        '#!/bin/sh\n'
        'case "$2" in\n'
        'show-environment) printf "HYPRLAND_INSTANCE_SIGNATURE=%s\\n" "$CURRENT";;\n'
        '*) printf "%s\\n" "$*" >>"$TRACE";;\n'
        'esac\n'
    )
    systemctl.chmod(0o755)
    env = {**os.environ, "PATH": f"{fake}:/usr/bin:/bin", "HOME": str(tmp_path),
           "XDG_RUNTIME_DIR": str(tmp_path), "HYPRLAND_INSTANCE_SIGNATURE": "old",
           "CURRENT": "new" if next_session_started else "old", "TRACE": str(trace)}
    result = subprocess.run([ROOT / "bin/kuwai-session-env", "--stop"], env=env, capture_output=True, timeout=5)
    assert result.returncode == 0, result.stderr
    if next_session_started:
        assert not trace.exists()
    else:
        stop, unset = trace.read_text().splitlines()
        assert stop.startswith("--user stop ")
        for unit in ("shell", "shell-broken", "sleepguard", "clipboard", "auth", "feeds", "wallpaper"):
            assert f"kuwai-{unit}.service" in stop.split()
        assert unset == "--user unset-environment WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE KUWAI_ENV_STAMP"
