import json
import re
import runpy
import subprocess
import sys
from pathlib import Path

import pytest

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


DELL = "Trickle Fast [Standard] Adaptive Custom"
END, START, TYPES = "charge_control_end_threshold", "charge_control_start_threshold", "charge_types"


def battery(tmp_path, name="BAT0", **files):
    at = tmp_path / "supplies" / name
    at.mkdir(parents=True)
    for key, value in {"type": "Battery", "status": "Charging", "capacity": 70, **files}.items():
        (at / key).write_text(f"{value}\n")
    return at


def ac(tmp_path, online=1):
    battery(tmp_path, "AC", type="Mains", online=online)


def load(tmp_path, monkeypatch, firmware=None):
    """The helper with sysfs in tmp_path; firmware() runs after each root script, like a driver that has its own mind."""
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path / "state"))
    monkeypatch.setenv("KUWAI_POWER_SUPPLY", str(tmp_path / "supplies"))
    monkeypatch.delenv("KUWAI_BATTERY_LIMIT_SYSFS", raising=False)
    mod = runpy.run_path(str(BIN))
    glob = mod["main"].__globals__
    glob["SYSFS_CANDIDATES"] = (tmp_path / "ideapad/conservation_mode",)
    calls = []

    class Runner:
        @staticmethod
        def run(cmd, **kw):
            calls.append(cmd)
            assert cmd[0] != "pkexec", "a test never asks for a password"
            done = subprocess.run(cmd, **kw)
            if firmware:
                firmware()
            return done

    glob["subprocess"] = Runner
    return lambda *a: mod["main"](["limit", *a]), calls, glob


def status(main, capsys):
    capsys.readouterr()
    assert main("status", "--json") == 0
    return json.loads(capsys.readouterr().out)


def value(at, name):
    return (at / name).read_text().strip()


VENDORS = {
    "thinkpad": {END: 100, START: 0},
    "asus-lg-samsung-toshiba": {END: 100},
    "huawei-system76": {END: 100, START: 0},
    "dell": {END: 100, START: 95, TYPES: DELL},
    "lenovo-new-kernel": {TYPES: "Fast [Standard] Long_Life"},
}


@pytest.mark.parametrize("vendor", VENDORS)
def test_on_and_off_on_every_kind_of_battery(tmp_path, monkeypatch, capsys, vendor):
    files = VENDORS[vendor]
    bat = battery(tmp_path, **files)

    def firmware():
        if TYPES in files and "[" not in value(bat, TYPES):
            now = value(bat, TYPES)
            (bat / TYPES).write_text(files[TYPES].replace("[Standard]", "Standard").replace(now, f"[{now}]") + "\n")

    main, _, _ = load(tmp_path, monkeypatch, firmware)
    before = {p.name for p in bat.iterdir()}
    first = status(main, capsys)
    assert first["supported"] and not first["enabled"] and first["note"] == ""
    assert main("on") == 0
    on = status(main, capsys)
    assert on["enabled"] and on["at"] == (80 if END in files else 0), "no number where the computer gives none"
    if END in files:
        assert value(bat, END) == "80"
    if START in files:
        assert value(bat, START) == "70"
    if vendor == "dell":
        assert "[Custom]" in value(bat, TYPES), "Dell only looks at the numbers in this mode"
    assert main("off") == 0
    assert not status(main, capsys)["enabled"]
    if TYPES in files:
        assert "[Standard]" in value(bat, TYPES)
    else:
        assert value(bat, END) == "100"
        assert START not in files or value(bat, START) == "0", "a start left at 70 would keep a battery at 80% from filling up"
    assert {p.name for p in bat.iterdir()} == before, "nothing is written that the computer doesn't offer"


@pytest.mark.parametrize("files", [
    {}, {TYPES: "Fast [Standard]"}, {END: ""}, {"scope": "Device", END: 100}, {"type": "Mains", END: 100},
])
def test_nothing_is_offered_where_the_computer_has_no_limit(tmp_path, monkeypatch, capsys, files):
    battery(tmp_path, **files)
    main, calls, _ = load(tmp_path, monkeypatch)
    assert status(main, capsys)["supported"] is False
    assert main("on") == 1 and calls == []


def test_a_limit_that_cannot_be_written_is_not_offered(tmp_path, monkeypatch, capsys):
    (battery(tmp_path, **{END: 100}) / END).chmod(0o444)
    main, _, _ = load(tmp_path, monkeypatch)
    assert status(main, capsys)["supported"] is False


def test_dell_numbers_count_only_in_custom_mode(tmp_path, monkeypatch, capsys):
    battery(tmp_path, **{END: 80, START: 70, TYPES: DELL})
    main, _, _ = load(tmp_path, monkeypatch)
    assert not status(main, capsys)["enabled"]


def test_two_batteries_are_set_together_and_half_a_limit_is_named(tmp_path, monkeypatch, capsys):
    one, two = battery(tmp_path, "BAT0", **{END: 100, START: 0}), battery(tmp_path, "BAT1", **{END: 80, START: 70})
    main, calls, _ = load(tmp_path, monkeypatch)
    half = status(main, capsys)
    assert not half["enabled"] and half["note"] == "partly"
    assert main("off") == 0 and value(two, END) == "100", "off also ends half a limit"
    assert main("on") == 0
    assert value(one, END) == value(two, END) == "80" and status(main, capsys)["enabled"]
    assert len(calls) == 2, "one password for both"


@pytest.mark.parametrize("kept,rc,at", [("85", 0, 85), ("100", 1, 80), ("0", 1, 80)])
def test_what_the_firmware_kept_is_what_is_said(tmp_path, monkeypatch, capsys, kept, rc, at):
    bat = battery(tmp_path, **{END: 100})
    main, _, _ = load(tmp_path, monkeypatch, lambda: (bat / END).write_text(kept + "\n"))
    assert main("on") == rc
    said = status(main, capsys)
    assert said["enabled"] is (rc == 0) and said["at"] == at


def test_a_limit_lost_after_a_restart_is_named_until_it_is_turned_off(tmp_path, monkeypatch, capsys):
    bat = battery(tmp_path, **{END: 100})
    main, _, _ = load(tmp_path, monkeypatch)
    assert main("on") == 0
    (bat / END).write_text("100\n")
    assert status(main, capsys)["note"] == "forgotten"
    assert main("on") == 0 and status(main, capsys)["note"] == ""
    assert main("off") == 0 and status(main, capsys)["note"] == ""


def test_top_up_once_goes_back_to_the_limit(tmp_path, monkeypatch, capsys):
    ac(tmp_path)
    bat = battery(tmp_path, **{END: 80, START: 70})
    main, _, _ = load(tmp_path, monkeypatch)
    assert main("once") == 0 and value(bat, END) == "100" and value(bat, START) == "0"
    said = status(main, capsys)
    assert said["once"] and said["note"] == ""
    (bat / "capacity").write_text("100\n")
    assert main("reconcile") == 0 and value(bat, END) == "80"


def test_lenovo_conservation_mode_goes_first_and_is_asked_as_before(tmp_path, monkeypatch, capsys):
    mode = tmp_path / "ideapad/conservation_mode"
    mode.parent.mkdir()
    mode.write_text("0\n")
    bat = battery(tmp_path, **{TYPES: "Fast [Standard] Long_Life"})
    main, calls, _ = load(tmp_path, monkeypatch)
    assert main("on") == 0 and mode.read_text() == "1\n"
    assert status(main, capsys) == {"supported": True, "enabled": True, "once": False, "path": str(mode)}
    assert calls == [] and value(bat, TYPES) == "Fast [Standard] Long_Life"
    assert not (tmp_path / "state/kuwai/battery-limit-wanted").exists()


def test_root_gets_one_fixed_script_and_the_word_on_or_off(tmp_path, monkeypatch):
    battery(tmp_path, **{END: 100})
    main, _, glob = load(tmp_path, monkeypatch)
    asked = []
    glob["supplies"] = lambda: Path("/sys/class/power_supply")
    glob["look"] = lambda: {"path": None, "enabled": False, "any": False, "at": 80}

    class Refused:
        @staticmethod
        def run(cmd, **_):
            asked.append(cmd)
            return subprocess.CompletedProcess(cmd, 126)

    glob["subprocess"] = Refused
    marker = tmp_path / "state/kuwai/battery-limit-wanted"
    marker.parent.mkdir(parents=True)
    marker.write_text("/tmp/evil 5")
    assert main("on") == 126
    assert asked == [["pkexec", "/usr/bin/sh", "-c", glob["ROOT_SCRIPT"], "sh", "on"]]


def test_the_part_for_every_start_runs_the_same_script():
    ours = runpy.run_path(str(BIN))["ROOT_SCRIPT"]
    part = BIN.parents[1] / "system/tune/usr/local/lib/kuwai/battery-limit"
    assert part.read_text() == "#!/bin/sh\nset -- on\n" + ours
    assert set(re.findall(r"charge_\w+\" (\w+)", ours)) == {"70", "80", "100", "0", "Custom", "Standard", "Long_Life"}


def thinkpad(state, name, new):
    if name == START and (new > 99 or new > state[END]) or name == END and new < state[START]:
        return
    state[name] = new


def dell(state, name, new):
    if name == START:
        state[START] = min(max(50, min(new, 95)), state[END] - 5)
    else:
        state[END] = max(max(55, min(new, 100)), state[START] + 5)


def chromeos_ec(state, name, new):
    if name == END and new >= state[START] or name == START and new <= state[END]:
        state[name] = new


@pytest.mark.parametrize("driver", [thinkpad, dell, chromeos_ec])
@pytest.mark.parametrize("start,end", [(0, 100), (95, 100), (50, 55), (55, 60), (70, 80)])
def test_the_order_of_writes_is_accepted_by_strict_drivers(tmp_path, driver, start, end):
    bat = battery(tmp_path, **{START: start, END: end})
    script = runpy.run_path(str(BIN))["ROOT_SCRIPT"].replace("/sys/class/power_supply", str(bat.parent), 1)
    state = {START: start, END: end}
    for word, want in (("on", 80), ("off", 100)):
        trace = subprocess.run(["sh", "-xc", script, "sh", word], capture_output=True, text=True).stderr
        writes = re.findall(r"^\+ put BAT0/(charge_control_\w+) (\d+)$", trace, re.M)
        assert writes
        for name, new in writes:
            driver(state, name, int(new))
        assert state[END] == want
        assert state[START] == (70 if word == "on" else 50 if driver is dell else 0)
