"""No test can reach the owner's running session. The suite's conftest points the runtime folder and both
buses at a folder of the run's own; these fail when that stops being true, before a test that forgot a fake
writes into the user manager (cf57c49c's teardown test once set HYPRLAND_INSTANCE_SIGNATURE=old there)."""
import os
import re
import sys
import subprocess
import tempfile
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
REAL_RUNTIME = f"/run/user/{os.getuid()}"


def test_the_runtime_folder_and_buses_belong_to_the_test_run():
    run = Path(tempfile.gettempdir()).resolve()
    runtime = Path(os.environ["XDG_RUNTIME_DIR"]).resolve()
    assert run in runtime.parents
    for name in ("DBUS_SESSION_BUS_ADDRESS", "DBUS_SYSTEM_BUS_ADDRESS"):
        address = os.environ[name]
        assert address.startswith(f"unix:path={runtime}/"), f"{name}={address}"
    for name in ("HYPRLAND_INSTANCE_SIGNATURE", "WAYLAND_DISPLAY", "DISPLAY", "YDOTOOL_SOCKET"):
        assert name not in os.environ, name


@pytest.mark.parametrize("probe", [
    ["systemctl", "--user", "show-environment"],
    ["busctl", "--user", "status"],
    ["busctl", "status"],
])
def test_a_helper_started_by_a_test_cannot_reach_a_real_manager_or_bus(probe):
    if subprocess.run(["sh", "-c", 'command -v "$1"', "sh", probe[0]], capture_output=True).returncode:
        pytest.skip(f"{probe[0]} is not installed")
    result = subprocess.run(probe, capture_output=True, text=True, timeout=10, env=dict(os.environ))
    assert result.returncode != 0, result.stdout[:200]


def test_no_session_test_names_the_real_runtime_folder_or_bus():
    pattern = re.compile(r"/run/user/|getuid\(\)|\$UID|"
                         r"""DBUS_(?:SESSION|SYSTEM)_BUS_ADDRESS["']\]?\s*[:=](?!\s*f?["']unix:path=(?:/nonexistent|\{))""")
    allowed = {Path(__file__).name}
    offenders = []
    for path in sorted((ROOT / "tests/session").rglob("*")):
        if path.is_file() and path.suffix in {".py", ".sh", ".lua", ".mjs"} and path.name not in allowed:
            for number, line in enumerate(path.read_text(errors="replace").splitlines(), 1):
                if pattern.search(line):
                    offenders.append(f"{path.relative_to(ROOT)}:{number}: {line.strip()}")
    assert not offenders, "\n".join(offenders)


def test_the_real_runtime_folder_is_not_where_tests_run():
    assert not os.environ["XDG_RUNTIME_DIR"].startswith(REAL_RUNTIME)


FAKE_MANAGER = """#!/bin/sh
case "$XDG_RUNTIME_DIR" in */runtime) exit 1 ;; esac
n=$(cat "$XDG_RUNTIME_DIR/reads" 2>/dev/null || echo 0)
echo $((n + 1)) >"$XDG_RUNTIME_DIR/reads"
echo HOME=/home/owner
if [ "$n" -ge 1 ] && [ -e "$XDG_RUNTIME_DIR/leak" ]; then echo PYTEST_VERSION=9.2.0; fi
"""


@pytest.mark.parametrize("leak", [False, True])
def test_a_run_fails_when_the_real_manager_gains_a_test_environment(tmp_path, leak):
    fake = tmp_path / "bin"
    fake.mkdir()
    (fake / "systemctl").write_text(FAKE_MANAGER)
    (fake / "systemctl").chmod(0o755)
    real = tmp_path / "owner-runtime"
    real.mkdir(mode=0o700)
    if leak:
        (real / "leak").touch()
    env = {"PATH": f"{fake}:/usr/bin:/bin", "HOME": str(tmp_path), "LANG": "C.UTF-8",
           "XDG_RUNTIME_DIR": str(real), "DBUS_SESSION_BUS_ADDRESS": f"unix:path={real}/bus",
           "TMPDIR": tempfile.gettempdir()}
    r = subprocess.run([sys.executable, "-m", "pytest", "-q", "-p", "no:cacheprovider",
                        "tests/session/test_live_session_isolation.py::test_the_real_runtime_folder_is_not_where_tests_run"],
                       cwd=ROOT, env=env, capture_output=True, text=True, timeout=120)
    assert (real / "reads").read_text().strip() == "2", "read once before isolating, once at the end"
    if leak:
        assert r.returncode == 1, r.stdout + r.stderr
        assert "gained a test's environment" in r.stderr and "PYTEST_VERSION=9.2.0" in r.stderr
    else:
        assert r.returncode == 0, r.stdout + r.stderr
