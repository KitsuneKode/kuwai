import json
import runpy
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


def test_top_up_reconciles_after_unplug_or_full(tmp_path: Path) -> None:
    limit = tmp_path / "limit"
    limit.write_text("1")
    supplies = tmp_path / "supplies"
    ac, battery = supplies / "ACAD", supplies / "BAT1"
    ac.mkdir(parents=True)
    battery.mkdir()
    (ac / "type").write_text("Mains")
    (battery / "type").write_text("Battery")
    env = {"HOME": str(tmp_path), "KUWAI_BATTERY_LIMIT_SYSFS": str(limit),
           "KUWAI_POWER_SUPPLY": str(supplies)}
    for end in ("unplug", "full", "100"):
        (ac / "online").write_text("1")
        (battery / "status").write_text("Charging")
        (battery / "capacity").write_text("80")
        assert run_cmd(["once"], env).returncode == 0
        assert run_cmd(["reconcile"], env).returncode == 0
        assert run_cmd(["status"], env).stdout.strip() == "once"
        if end == "unplug":
            (ac / "online").write_text("0")
        elif end == "full":
            (battery / "status").write_text("Full")
        else:
            (battery / "capacity").write_text("100")
        assert run_cmd(["reconcile"], env).returncode == 0
        assert limit.read_text().strip() == "1"
        assert not (tmp_path / ".local/state/kuwai/battery-top-up-once").exists()
    assert run_cmd(["off"], env).returncode == 0
    assert run_cmd(["reconcile"], env).returncode == 0
    assert limit.read_text().strip() == "0"


def test_failed_limit_write_preserves_pending_restore(tmp_path: Path) -> None:
    limit = tmp_path / "limit"
    limit.write_text("1")
    env = {"HOME": str(tmp_path), "KUWAI_BATTERY_LIMIT_SYSFS": str(limit)}
    assert run_cmd(["once"], env).returncode == 0
    limit.rename(tmp_path / "unavailable")
    assert run_cmd(["on"], env).returncode != 0
    assert (tmp_path / ".local/state/kuwai/battery-top-up-once").exists()


def test_ignored_hardware_write_keeps_restore_retryable(tmp_path, monkeypatch):
    limit = tmp_path / "limit"
    limit.write_text("1")
    ac = tmp_path / "power/AC"
    ac.mkdir(parents=True)
    (ac / "type").write_text("Mains")
    (ac / "online").write_text("1")
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    monkeypatch.setenv("KUWAI_BATTERY_LIMIT_SYSFS", str(limit))
    monkeypatch.setenv("KUWAI_POWER_SUPPLY", str(ac.parent))
    main = runpy.run_path(str(BIN))["main"]
    marker = tmp_path / "kuwai/battery-top-up-once"
    write = Path.write_text
    with monkeypatch.context() as m:
        m.setattr(Path, "write_text", lambda p, s, **kw: len(s) if p == limit else write(p, s, **kw))
        assert main(["limit", "once"]) != 0
        assert not marker.exists()
        write(limit, "0")
        write(marker, "1")
        write(ac / "online", "0")
        assert main(["limit", "reconcile"]) != 0
        assert marker.exists()
    assert main(["limit", "reconcile"]) == 0
    assert limit.read_text().strip() == "1"
    assert not marker.exists()
    assert main(["limit", "once"]) != 0
