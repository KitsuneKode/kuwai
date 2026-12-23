"""lib/kuwai_hardware.py: what the hardware says about itself; anything unread is unknown, never fine."""
import importlib.util
import json
import os
from pathlib import Path
import subprocess

import pytest

ROOT = Path(__file__).resolve().parents[1]
DAY = 86400


@pytest.fixture
def hw(tmp_path, monkeypatch):
    for name in ("sys", "proc", "root"):
        (tmp_path / name).mkdir()
    monkeypatch.setenv("KUWAI_SYS", str(tmp_path / "sys"))
    monkeypatch.setenv("KUWAI_PROC", str(tmp_path / "proc"))
    monkeypatch.setenv("KUWAI_SYSROOT", str(tmp_path / "root"))
    spec = importlib.util.spec_from_file_location("hardware", ROOT / "lib/kuwai_hardware.py")
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    m.tmp = tmp_path
    return m


def put(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(text) if isinstance(text, bytes) else path.write_text(text)


GOOD = {"SmartUpdated": 5, "SmartCriticalWarning": []}


@pytest.mark.parametrize("state,detail,status,words", [
    (GOOD, {"percent_used": 18, "media_errors": 0}, "ok", "healthy, 18%"),
    (GOOD, {"percent_used": 80, "media_errors": 0}, "warn", "80% of its rated life"),
    (GOOD, {"percent_used": 3, "media_errors": 2}, "warn", "2 read or write errors"),
    (GOOD, {}, "skipped", "unknown"),
    ({"SmartUpdated": 0, "SmartCriticalWarning": []}, {"percent_used": 1, "media_errors": 0}, "skipped", "unknown"),
    ({"SmartUpdated": 5, "SmartCriticalWarning": ["readonly", "new"]}, {}, "bad", "only be read now, it reports a fault"),
])
def test_nvme_health(hw, state, detail, status, words):
    got = hw.nvme_verdict("Disk", state, detail)
    assert got[0] == status and words in got[1]


@pytest.mark.parametrize("state,status", [
    ({}, "skipped"),
    ({"SmartSupported": True, "SmartEnabled": True, "SmartUpdated": 0}, "skipped"),
    ({"SmartSupported": True, "SmartEnabled": True, "SmartUpdated": 5, "SmartFailing": True}, "bad"),
    ({"SmartSupported": True, "SmartEnabled": True, "SmartUpdated": 5, "SmartFailing": False, "SmartNumBadSectors": -1}, "skipped"),
    ({"SmartSupported": True, "SmartEnabled": True, "SmartUpdated": 5, "SmartFailing": False, "SmartNumBadSectors": 3}, "warn"),
    ({"SmartSupported": True, "SmartEnabled": True, "SmartUpdated": 5, "SmartFailing": False, "SmartNumBadSectors": 0}, "ok"),
])
def test_sata_health(hw, state, status):
    assert hw.ata_verdict("Disk", state)[0] == status


def test_drives_are_read_over_the_system_bus_without_root(hw, monkeypatch):
    objects = {"/d/a": {hw.UDISKS + ".Drive": {"Model": {"type": "s", "data": "Micron X"}},
                        hw.NVME: {"SmartUpdated": {"type": "t", "data": 9}, "SmartCriticalWarning": {"type": "as", "data": []}}},
               "/d/usb": {hw.UDISKS + ".Drive": {"Model": {"type": "s", "data": "Stick"}}}}
    answers = {"GetManagedObjects": objects, "SmartGetAttributes": {"percent_used": {"type": "y", "data": 7}, "media_errors": {"type": "t", "data": 0}}}
    asked = []

    def run(cmd, **_):
        asked.append(cmd)
        method = next(a for a in cmd if a in answers)
        return subprocess.CompletedProcess(cmd, 0, json.dumps({"type": "x", "data": [answers[method]]}), "")
    monkeypatch.setattr(hw.subprocess, "run", run)
    assert [(c[1], c[2]) for c in hw.ssd()] == [("ok", "Micron X: healthy, 7% of its rated life used")]
    assert all(cmd[0] == "busctl" for cmd in asked)


def test_no_disk_service_is_unknown_with_one_line_on_what_is_needed(hw, monkeypatch):
    monkeypatch.setattr(hw, "bus", lambda *a: None)
    (row,) = hw.ssd()
    assert row[1] == "skipped" and "unknown" in row[2] and "udisks2" in row[3]


def throttle(hw, count, ms, up=10 * DAY):
    for cpu in (0, 1):
        for part in ("core", "package"):
            put(hw.tmp / f"sys/devices/system/cpu/cpu{cpu}/thermal_throttle/{part}_throttle_count", f"{count * cpu}\n")
            put(hw.tmp / f"sys/devices/system/cpu/cpu{cpu}/thermal_throttle/{part}_throttle_total_time_ms", f"{ms * cpu}\n")
    put(hw.tmp / "proc/uptime", f"{up}.5 9.0\n")


def test_heat_is_judged_by_time_not_by_a_scary_count(hw):
    assert hw.heat()[1] == "skipped"
    throttle(hw, 0, 0)
    assert hw.heat()[1:3] == ("ok", "never slowed down for heat since startup")
    throttle(hw, 872979, 3463189)
    assert hw.heat()[1:3] == ("ok", "slowed down for heat for 58 minutes in the 10 days since startup")
    throttle(hw, 9, 6 * 3600 * 1000)
    assert hw.heat()[1] == "warn"


def test_firmware_list_never_there_old_and_fresh(hw, monkeypatch):
    monkeypatch.setattr(hw.shutil, "which", lambda name: None)
    assert hw.firmware()[1] == "skipped"
    monkeypatch.setattr(hw.shutil, "which", lambda name: "/usr/bin/" + name)
    assert hw.firmware()[1] == "skipped", "a folder that can't be read is unknown, not empty"
    (hw.tmp / "root/var/lib/fwupd").mkdir(parents=True)
    never = hw.firmware()
    assert never[1] == "warn" and "never downloaded" in never[2] and never[3] == "kuwai firmware"
    kept = hw.tmp / "root/var/lib/fwupd/metadata/lvfs/firmware.xml.zst"
    put(kept, "x")
    os.utime(kept, (1000, 1000))
    assert hw.firmware(1000 + 40 * DAY)[1:3] == ("warn", "the list of firmware updates is 40 days old")
    assert hw.firmware(1000 + 5 * DAY)[1] == "ok"


def layout(hw, source, blocks):
    put(hw.tmp / "proc/self/mountinfo", f"1 0 8:1 / / rw - ext4 {source} rw\n")
    for name, (uuid, dm, below) in blocks.items():
        here = hw.tmp / "sys/class/block" / name
        here.mkdir(parents=True)
        if uuid:
            put(here / "dm/uuid", uuid)
            put(here / "dm/name", dm)
        for part in below:
            (here / "slaves" / part).mkdir(parents=True)


@pytest.mark.parametrize("source,blocks,status", [
    ("/dev/nvme0n1p6", {"nvme0n1p6": ("", "", [])}, "warn"),
    ("/dev/mapper/root", {"dm-0": ("CRYPT-LUKS2-ab-root", "root", ["sda2"]), "sda2": ("", "", [])}, "ok"),
    ("/dev/mapper/vg-root", {"dm-1": ("LVM-ab", "vg-root", ["dm-0"]), "dm-0": ("CRYPT-LUKS2-ab", "pv", ["sda2"]), "sda2": ("", "", [])}, "ok"),
    ("/dev/mapper/vg-root", {"dm-1": ("LVM-ab", "vg-root", ["dm-0", "sdb1"]), "dm-0": ("CRYPT-LUKS2-ab", "pv", []), "sdb1": ("", "", [])}, "warn"),
    ("zroot/ROOT", {}, "skipped"),
])
def test_encryption_follows_what_the_system_disk_sits_on(hw, source, blocks, status):
    layout(hw, source, blocks)
    assert hw.encryption()[1] == status


def test_secure_boot_and_tpm(hw):
    assert hw.secure_boot()[1] == "skipped" and hw.tpm()[1] == "skipped"
    var = hw.tmp / "sys/firmware/efi/efivars/SecureBoot-8be4df61"
    for raw, status in ((b"", "skipped"), (b"\6\0\0\0\0", "warn"), (b"\6\0\0\0\1", "ok")):
        put(var, raw)
        assert hw.secure_boot()[1] == status
    put(hw.tmp / "sys/class/tpm/tpm0/tpm_version_major", "2\n")
    assert hw.tpm()[1:3] == ("ok", "security chip (TPM 2.0) present")


def test_kuwai_firmware_treats_nothing_to_do_as_fine_and_a_failure_as_one(tmp_path):
    env = {"HOME": str(tmp_path), "XDG_STATE_HOME": str(tmp_path), "PATH": f"{tmp_path}:/usr/bin:/bin"}
    tool = tmp_path / "fwupdmgr"
    for refresh, updates, code in ((0, 0, 0), (2, 2, 0), (1, 0, 1), (0, 1, 1)):
        tool.write_text(f'#!/bin/sh\n[ "$1" = refresh ] && exit {refresh}\nexit {updates}\n')
        tool.chmod(0o755)
        assert subprocess.run([ROOT / "bin/kuwai", "firmware"], env=env, capture_output=True).returncode == code


PROFILES = json.loads((ROOT / "tests/hardware-profiles.json").read_text())


@pytest.mark.parametrize("profile", PROFILES, ids=lambda p: p["id"])
def test_machine_decisions(hw, profile):
    import runpy
    p = profile
    cls = hw.sys_dir() / "class"
    output = ""
    for card, (vendor, *outputs) in p["cards"].items():
        put(cls / f"drm/card{card}/device/vendor", "0x" + vendor)
        for output in outputs:
            put(cls / f"drm/card{card}-{output}/status", "connected")
    put(hw.proc_dir() / "uptime", "900.0 0")
    put(hw.proc_dir() / "cpuinfo", "processor : 0\n" * p["threads"])
    put(cls / "power_supply/mouse/type", "Battery")
    put(cls / "power_supply/mouse/scope", "Device")
    if p.get("battery"):
        put(hw.proc_dir() / "acpi/button/lid/LID7/state", "state: open")
        put(cls / "power_supply/BATT9/type", "Battery")
        put(cls / "power_supply/BATT9/status", "Discharging")
        put(cls / "backlight/panel/max_brightness", "255")
    if p.get("usb"):
        put(cls / "power_supply/ucsi-source-psy-USBC000:001/online", "1")
    for i in range(p.get("pads", 0)):
        put(cls / f"input/event{i}/dev", f"13:{i}")
        put(hw.root_dir() / f"run/udev/data/c13:{i}", "E:ID_INPUT_TOUCHPAD=1\n")
    if p.get("wifi"):
        (cls / "net/private/wireless").mkdir(parents=True)
    if p.get("bt"):
        (cls / "bluetooth/hci2").mkdir(parents=True)
    width, height, scale, transform = p["display"]
    monitor = dict(name=output, width=width, height=height, scale=scale, transform=transform, refreshRate=60)
    data = hw.hardware_preview([monitor])
    assert data["lid"] == p.get("battery", False)
    assert data["threads"] == p["threads"] and data["touchpads"] == p.get("pads", 0)
    assert data["batteries"] == data["backlights"] == int(p.get("battery", False))
    assert data["wifi"] == p.get("wifi", False) and data["bluetooth"] == p.get("bt", False)
    report = runpy.run_path(str(ROOT / "bin/kuwai-display-report"))
    assert report["analyze_monitor"](monitor, 0)["logical"] == dict(zip(("width", "height"), p["logical"]))
    expected = p["primary"]
    env = {"HOME": str(hw.tmp), "PATH": "/usr/bin", "XDG_RUNTIME_DIR": str(hw.tmp)}
    result = subprocess.run(["lua", "-"], input=r"""
package.path = 'hypr/?.lua;' .. package.path
local vars = {}
hl = {on = function() end, env = function(k, v) vars[k] = v end, config = function() end}
local K = require("kuwai.core")
local open, popen = io.open, io.popen
io.popen = function(cmd)
    local probe = cmd:gsub(" /sys/", " ./sys/"):gsub(" /proc/", " ./proc/")
    return popen('cd "$HOME" && ' .. probe .. ' | cut -c2-')
end
io.open = function(path, mode)
    return open(os.getenv("HOME") .. path, mode)
end
local gpu = require("kuwai.gpu")
print(gpu.primary, gpu.profile, #gpu.batteries, vars.GBM_BACKEND or "-", vars.AQ_DRM_DEVICES or "-")
""", cwd=ROOT, env=env, text=True, capture_output=True, check=True)
    primary, mode, batteries, backend, devices = result.stdout.splitlines()[-1].split()
    assert (primary, mode, int(batteries)) == (expected, p["profile"], data["batteries"])
    assert backend == ("nvidia-drm" if expected == "nvidia" else "-")
    if "first" in p:
        assert devices.split(":")[0] == "/dev/dri/" + p["first"]


def test_lid_and_trackpad_are_independent_of_battery_and_update_on_rescan(hw):
    cls = hw.sys_dir() / "class/input"
    assert hw.inputs() == {"lid": False, "touchpads": 0}
    put(cls / "input42/name", "Lid Switch")
    put(cls / "event3/dev", "13:61")
    put(hw.root_dir() / "run/udev/data/c13:61", "E:ID_INPUT_TOUCHPAD=1")
    assert hw.inputs() == {"lid": True, "touchpads": 1}
    (cls / "event3/dev").unlink()
    assert hw.inputs() == {"lid": True, "touchpads": 0}
