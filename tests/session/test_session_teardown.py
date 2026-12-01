import os
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]


def run_stop(tmp_path, manager_signature):
    fake = tmp_path / "bin"
    fake.mkdir()
    runtime = tmp_path / "runtime"
    runtime.mkdir(mode=0o700)
    trace = tmp_path / "trace"
    stubs = {
        "systemctl": 'case "$2" in\n'
                     'show-environment) printf "HYPRLAND_INSTANCE_SIGNATURE=%s\\n" "$CURRENT";;\n'
                     '*) printf "%s\\n" "$*" >>"$TRACE";;\n'
                     'esac\n',
        "dbus-update-activation-environment": 'printf "dbus %s\\n" "$*" >>"$TRACE"\n',
    }
    for name, body in stubs.items():
        (fake / name).write_text("#!/bin/sh\n" + body)
        (fake / name).chmod(0o755)
    env = {"PATH": f"{fake}:/usr/bin:/bin", "HOME": str(tmp_path), "LANG": "C.UTF-8",
           "XDG_RUNTIME_DIR": str(runtime),
           "DBUS_SESSION_BUS_ADDRESS": f"unix:path={runtime}/bus",
           "DBUS_SYSTEM_BUS_ADDRESS": f"unix:path={runtime}/system_bus_socket",
           "HYPRLAND_INSTANCE_SIGNATURE": "old", "CURRENT": manager_signature, "TRACE": str(trace)}
    result = subprocess.run([ROOT / "bin/kuwai-session-env", "--stop"], env=env, capture_output=True, timeout=5)
    assert result.returncode == 0, result.stderr
    return trace.read_text().splitlines() if trace.exists() else []


@pytest.mark.parametrize("next_session_started", [False, True])
def test_only_the_session_that_owns_the_manager_environment_can_stop_its_units(tmp_path, next_session_started):
    calls = run_stop(tmp_path, "new" if next_session_started else "old")
    if next_session_started:
        assert calls == []
        return
    stop, unset = calls
    assert stop.startswith("--user stop ")
    for unit in ("shell", "shell-broken", "sleepguard", "clipboard", "auth", "feeds", "wallpaper"):
        assert f"kuwai-{unit}.service" in stop.split()
    assert unset == "--user unset-environment WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE KUWAI_ENV_STAMP"


def test_stopping_never_publishes_an_environment(tmp_path):
    assert not any(c.startswith("dbus ") for c in run_stop(tmp_path, "old"))
