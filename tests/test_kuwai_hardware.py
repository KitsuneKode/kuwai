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
