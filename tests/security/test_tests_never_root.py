import shutil
import subprocess
from pathlib import Path

import pytest


def test_no_test_can_ask_the_owner_for_a_password():
    status = Path("/proc/self/status").read_text()
    assert "NoNewPrivs:\t1\n" in status, "sudo and pkexec would reach the owner's real password check"


@pytest.mark.skipif(not shutil.which("busctl"), reason="needs busctl")
@pytest.mark.parametrize("bus", ["--system", "--user"])
def test_a_program_with_an_environment_of_its_own_finds_no_bus(bus):
    r = subprocess.run(["busctl", bus, "status"], env={"PATH": "/usr/bin:/bin"}, capture_output=True, text=True, timeout=20)
    assert r.returncode != 0, "systemctl would reach the owner's machine"
