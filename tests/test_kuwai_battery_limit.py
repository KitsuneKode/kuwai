import json
import subprocess
import sys
from pathlib import Path

BIN = Path(__file__).resolve().parents[1] / "bin" / "kuwai-battery-limit"


def run_cmd(args: list[str], env: dict[str, str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, str(BIN), *args],
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )


def test_battery_limit_lifecycle(tmp_path: Path) -> None:
    sysfs = tmp_path / "battery_conservation"
    sysfs.write_text("0\n", encoding="utf-8")
    env = {
        "PATH": "/usr/bin:/bin",
        "HOME": str(tmp_path),
        "XDG_STATE_HOME": str(tmp_path / "state"),
        "KUWAI_BATTERY_LIMIT_SYSFS": str(sysfs),
    }

    assert run_cmd(["status"], env).stdout.strip() == "off"
    assert run_cmd(["on"], env).returncode == 0
    assert sysfs.read_text(encoding="utf-8").strip() == "1"
    assert run_cmd(["status"], env).stdout.strip() == "on"

    assert run_cmd(["once"], env).returncode == 0
    assert sysfs.read_text(encoding="utf-8").strip() == "0"
    payload = json.loads(run_cmd(["status", "--json"], env).stdout)
    assert payload["supported"] is True
    assert payload["enabled"] is False
    assert payload["once"] is True

    assert run_cmd(["toggle"], env).returncode == 0
    assert sysfs.read_text(encoding="utf-8").strip() == "1"
    assert run_cmd(["status"], env).stdout.strip() == "on"


def test_battery_limit_unsupported(tmp_path: Path) -> None:
    env = {
        "PATH": "/usr/bin:/bin",
        "HOME": str(tmp_path),
        "XDG_STATE_HOME": str(tmp_path / "state"),
        "KUWAI_BATTERY_LIMIT_SYSFS": str(tmp_path / "missing"),
    }
    res = run_cmd(["status", "--json"], env)
    assert res.returncode == 0
    assert json.loads(res.stdout)["supported"] is False
