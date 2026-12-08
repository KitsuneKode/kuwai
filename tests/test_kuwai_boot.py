"""kuwai-boot: the systems a machine can restart into, read without privilege, hidden with one system or no UEFI, and an ID that reaches a command only checked and only as one argument."""
import json
import os
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_boot as boot  # noqa: E402

EFIBOOTMGR = """BootCurrent: 0001
Timeout: 0 seconds
BootOrder: 0001,0004,2001,2002,2003
Boot0001* EFI Hard Drive (Micron MTFDKCD512TGE-1BK1AABLA)\tPciRoot(0x0)/Pci(0x6,0x0)/NVMe(0x1,00-A0)/HD(5,GPT,c154c208,0x22595000,0x200000)RC
Boot0004* Windows Boot Manager\tHD(1,GPT,43c6cc5b,0x800,0x82000)/\\EFI\\Microsoft\\Boot\\bootmgfw.efi57494e444f5753
Boot0005  Old Fedora\tHD(1,GPT,43c6cc5b,0x800,0x82000)/\\EFI\\fedora\\shimx64.efi
Boot2001* EFI USB Device\tRC
Boot2002* EFI DVD/CDROM\tRC
Boot2003* EFI Network\tRC
"""

BOOTCTL = json.dumps([
    {"type": "type1", "id": "arch.conf", "title": "Arch Linux", "showTitle": "Arch Linux (linux)", "isReported": True, "isDefault": True, "isSelected": True},
    {"type": "type1", "id": "arch-fallback.conf", "title": "Arch Linux", "showTitle": "Arch Linux (fallback)", "isReported": True, "isDefault": False, "isSelected": False},
    {"type": "loader", "id": "auto-windows", "showTitle": "Windows Boot Manager", "isReported": True},
    {"type": "loader", "id": "auto-reboot-to-firmware-setup", "showTitle": "Reboot Into Firmware Interface", "isReported": True},
    {"type": "loader", "id": "auto-efi-shell", "showTitle": "EFI Shell", "isReported": True},
    {"type": "type1", "id": "stale.conf", "showTitle": "Not on the loader's list", "isReported": False},
    {"type": "type1", "id": "-x; reboot", "showTitle": "Evil"},
    "junk",
])


def test_efibootmgr_lists_only_active_systems_on_a_disk_in_boot_order():
    entries, current, nxt = boot.parse_efibootmgr(EFIBOOTMGR)
    assert [e["id"] for e in entries] == ["0001", "0004"]
    assert entries[0]["current"] and entries[0]["default"]
    assert entries[1]["title"] == "Windows Boot Manager"
    assert current == "0001" and nxt == ""
    assert [t["id"] for t in boot.targets(entries)] == ["0004"]


def test_efibootmgr_reads_bootnext():
    _, _, nxt = boot.parse_efibootmgr("BootNext: 0004\n" + EFIBOOTMGR)
    assert nxt == "0004"


def test_one_system_shows_no_rows():
    single = "BootCurrent: 0001\nBootOrder: 0001,2001\nBoot0001* Linux Boot Manager\tHD(1,GPT,x)/File(\\EFI\\systemd\\systemd-bootx64.efi)\nBoot2001* EFI USB Device\tRC\n"
    entries, _, _ = boot.parse_efibootmgr(single)
    assert len(entries) == 1 and boot.targets(entries) == []
    assert boot.targets([]) == []


def test_bootctl_keeps_reported_systems_and_drops_loader_tools_and_bad_ids():
    entries = boot.parse_bootctl(BOOTCTL)
    assert [e["id"] for e in entries] == ["arch.conf", "arch-fallback.conf", "auto-windows"]
    assert entries[0]["current"] and entries[0]["default"]
    assert entries[2]["title"] == "Windows Boot Manager"
    assert [t["id"] for t in boot.targets(entries)] == ["arch-fallback.conf", "auto-windows"]
    assert boot.parse_bootctl("not json") == [] and boot.parse_bootctl("{}") == []


def test_titles_from_firmware_are_plain_and_short():
    assert boot.clean_title("Win\x1b[31mdows\n") == "Win [31mdows"
    assert len(boot.clean_title("x" * 500)) == boot.MAX_TITLE


@pytest.mark.parametrize("via,eid,ok", [
    ("efibootmgr", "0004", True), ("efibootmgr", "000g", False), ("efibootmgr", "00041", False),
    ("efibootmgr", "-n 1", False), ("systemd-boot", "arch.conf", True), ("systemd-boot", "auto-windows", True),
    ("systemd-boot", "-help", False), ("systemd-boot", "a/b", False), ("systemd-boot", "a b", False),
    ("systemd-boot", "x" * 200, False), ("systemd-boot", "", False), ("systemd-boot", None, False), ("", "0004", False),
])
def test_ids_are_checked_by_their_form(via, eid, ok):
    assert boot.valid_id(via, eid) is ok


def found_efi(nxt=""):
    entries, _, _ = boot.parse_efibootmgr(EFIBOOTMGR)
    return {"via": "efibootmgr", "entries": entries, "targets": boot.targets(entries), "next": nxt}


def found_sdboot():
    entries = boot.parse_bootctl(BOOTCTL)
    return {"via": "systemd-boot", "entries": entries, "targets": boot.targets(entries)}


def test_systemd_boot_restarts_through_systemctl_with_one_argument():
    assert boot.reboot_argv("auto-windows", found_sdboot()) == ["systemctl", "reboot", "--boot-loader-entry=auto-windows"]
    assert boot.reboot_argv("arch.conf", found_sdboot()) is None, "the running system is not a target"
    assert boot.reboot_argv("nope.conf", found_sdboot()) is None, "only what the loader lists now"


def test_the_firmware_restarts_only_once_bootnext_reads_back():
    assert boot.reboot_argv("0004", found_efi("")) is None
    assert boot.reboot_argv("0004", found_efi("0001")) is None
    assert boot.reboot_argv("0004", found_efi("0004")) == ["systemctl", "reboot"]
    assert boot.reboot_argv("2001", found_efi("2001")) is None, "a USB slot is not a system"


def test_prepare_asks_polkit_to_run_root_owned_efibootmgr_with_argv_only(monkeypatch):
    calls = []
    monkeypatch.setattr(boot, "efibootmgr_path", lambda: "/usr/bin/efibootmgr")
    monkeypatch.setattr(boot.shutil, "which", lambda n: "/usr/bin/pkexec" if n == "pkexec" else None)
    monkeypatch.setattr(boot, "run", lambda cmd, timeout=5: calls.append(cmd) or subprocess.CompletedProcess(cmd, 0, "", ""))
    assert boot.prepare("0004", found_efi()) == 0
    assert calls == [["/usr/bin/pkexec", "/usr/bin/efibootmgr", "--bootnext", "0004"]]
    calls.clear()
    assert boot.prepare("0001", found_efi()) == 2, "the running system"
    assert boot.prepare("0004; reboot", found_efi()) == 2
    assert calls == []
    assert boot.prepare("auto-windows", found_sdboot()) == 0 and calls == [], "systemd-boot needs no privilege"


def test_prepare_reports_a_refused_prompt(monkeypatch, capsys):
    monkeypatch.setattr(boot, "efibootmgr_path", lambda: "/usr/bin/efibootmgr")
    monkeypatch.setattr(boot.shutil, "which", lambda n: "/usr/bin/pkexec")
    monkeypatch.setattr(boot, "run", lambda cmd, timeout=5: subprocess.CompletedProcess(cmd, 126, "", ""))
    assert boot.prepare("0004", found_efi()) == 4
    err = capsys.readouterr().err
    assert "pkexec" not in err and "/usr" not in err and "126" not in err


def test_only_a_root_owned_unwritable_efibootmgr_is_used(tmp_path):
    mine = tmp_path / "efibootmgr"
    mine.write_text("#!/bin/sh\n")
    mine.chmod(0o755)
    if os.getuid() != 0:
        assert boot.efibootmgr_path((str(mine),)) is None, "a copy the user owns is never run as root"
    assert boot.efibootmgr_path((str(tmp_path / "missing"),)) is None


def test_no_uefi_hides_everything(tmp_path):
    assert boot.discover(root=str(tmp_path)) == {"via": "", "entries": [], "targets": []}


def test_discover_prefers_systemd_boot_and_falls_back_to_the_firmware(tmp_path, monkeypatch):
    (tmp_path / "sys/firmware/efi").mkdir(parents=True)
    monkeypatch.setattr(boot.shutil, "which", lambda n: "/usr/bin/" + n)
    monkeypatch.setattr(boot, "efibootmgr_path", lambda: "/usr/bin/efibootmgr")
    outputs = {"bootctl": BOOTCTL, "/usr/bin/efibootmgr": EFIBOOTMGR}
    monkeypatch.setattr(boot, "run", lambda cmd, timeout=5: subprocess.CompletedProcess(cmd, 0, outputs[cmd[0]], ""))
    assert boot.discover(root=str(tmp_path))["via"] == "systemd-boot"
    outputs["bootctl"] = "[]"
    found = boot.discover(root=str(tmp_path))
    assert found["via"] == "efibootmgr" and [t["id"] for t in found["targets"]] == ["0004"]


def test_main_execs_the_reboot_or_refuses(monkeypatch):
    monkeypatch.setattr(boot, "discover", lambda: found_sdboot())
    seen = []
    assert boot.main(["reboot", "auto-windows"], execvp=lambda f, a: seen.append(a)) == 1
    assert seen == [["systemctl", "reboot", "--boot-loader-entry=auto-windows"]]
    assert boot.main(["reboot", "arch.conf"], execvp=lambda f, a: pytest.fail("rebooted into the running system")) == 2
    assert boot.main(["bogus"]) == 64


def test_the_cli_lists_json(tmp_path):
    env = {"HOME": str(tmp_path), "PATH": "/nonexistent"}
    r = subprocess.run([sys.executable, str(ROOT / "bin/kuwai-boot"), "list"], env=env, capture_output=True, text=True, timeout=10)
    assert r.returncode == 0, r.stderr
    out = json.loads(r.stdout)
    assert set(out) >= {"via", "entries", "targets"}
