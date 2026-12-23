"""kuwai drive: a USB drive is opened and ejected whole, and never the disk the system runs from."""
import json
import os
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_drive as drive  # noqa: E402

PART = {"name": "sda1", "path": "/dev/sda1", "type": "part", "label": "PHOTOS", "fstype": "exfat", "size": 60, "mountpoints": ["/run/media/me/PHOTOS"]}
STICK = {"name": "sda", "path": "/dev/sda", "type": "disk", "tran": "usb", "hotplug": True, "rm": True, "label": None, "vendor": "SanDisk ", "model": "Ultra", "mountpoints": [None], "children": [PART]}
INSIDE = {"name": "nvme0n1", "path": "/dev/nvme0n1", "type": "disk", "tran": "nvme", "hotplug": False, "mountpoints": [None],
          "children": [{"name": "nvme0n1p1", "path": "/dev/nvme0n1p1", "type": "part", "mountpoints": ["/"]}]}


@pytest.fixture
def desk(tmp_path, monkeypatch):
    fake = tmp_path / "bin"
    fake.mkdir()
    (fake / "lsblk").write_text(f'#!/bin/sh\ncat "{tmp_path}/blocks"\n')
    (fake / "udisksctl").write_text(f'#!/bin/sh\necho "$1 $4" >> "{tmp_path}/said"\n[ -e "{tmp_path}/$1.fails" ] && {{ cat "{tmp_path}/$1.fails" >&2; exit 1; }}\n'
                                    '[ "$1" = mount ] && echo "Mounted $4 at /run/media/me/PHOTOS"\nexit 0\n')
    for f in fake.iterdir():
        f.chmod(0o755)
    monkeypatch.setenv("PATH", f"{fake}:/usr/bin:/bin")
    monkeypatch.setattr(drive, "holders", lambda points: ["kitty"])

    class Desk:
        def has(self, *blocks):
            (tmp_path / "blocks").write_text(json.dumps({"blockdevices": blocks}))

        def fails(self, verb, why="Error: target is busy"):
            (tmp_path / f"{verb}.fails").write_text(why)

        @property
        def said(self):
            return (tmp_path / "said").read_text().split("\n")[:-1] if (tmp_path / "said").exists() else []

    return Desk()


def test_every_part_is_unmounted_before_the_drive_goes_off(desk):
    second = {**PART, "name": "sda2", "path": "/dev/sda2", "label": "TWO", "mountpoints": ["/run/media/me/TWO"]}
    desk.has(INSIDE, {**STICK, "children": [PART, second]})
    assert drive.eject("PHOTOS") == {"ok": True, "path": "/dev/sda", "title": "PHOTOS", "off": True}
    assert desk.said == ["unmount /dev/sda1", "unmount /dev/sda2", "power-off /dev/sda"]


def test_an_app_that_holds_it_is_named_and_the_drive_stays_on(desk, capsys):
    desk.has(STICK)
    desk.fails("unmount")
    assert drive.main(["eject", "/dev/sda", "--json"]) == 1
    assert json.loads(capsys.readouterr().out) == {"ok": False, "why": "busy", "apps": ["kitty"]}
    assert desk.said == ["unmount /dev/sda1"]


def test_an_unlocked_drive_is_locked_again(desk):
    inner = {"name": "luks-1", "path": "/dev/mapper/luks-1", "type": "crypt", "fstype": "ext4", "mountpoints": ["/run/media/me/SAFE"]}
    desk.has({**STICK, "children": [{**PART, "fstype": "crypto_LUKS", "mountpoints": [None], "children": [inner]}]})
    drive.eject("/dev/sda")
    assert desk.said == ["unmount /dev/mapper/luks-1", "lock /dev/sda1", "power-off /dev/sda"]


def test_the_system_runs_from_it_so_it_is_left_alone(desk):
    desk.has({**STICK, "children": [{**PART, "mountpoints": ["/"]}]})
    with pytest.raises(drive.Refused) as e:
        drive.eject("/dev/sda")
    assert e.value.why == "system" and desk.said == []


def test_a_disk_inside_the_computer_is_never_a_drive_to_eject(desk):
    desk.has(INSIDE)
    for name in ("/dev/nvme0n1", "nvme0n1", ""):
        with pytest.raises(drive.Refused) as e:
            drive.eject(name)
        assert e.value.why == "missing"
    assert desk.said == [] and drive.listing() == []


def test_opening_mounts_the_largest_part_that_has_files(desk):
    small = {**PART, "name": "sda9", "path": "/dev/sda9", "size": 1, "mountpoints": [None], "label": "EFI"}
    desk.has({**STICK, "children": [small, {**PART, "mountpoints": [None]}]})
    assert drive.mount("/dev/sda")["at"] == "/run/media/me/PHOTOS"
    assert desk.said == ["mount /dev/sda1"]
    desk.has(STICK)
    assert drive.mount("/dev/sda")["at"] == "/run/media/me/PHOTOS"
    assert len(desk.said) == 1


def test_a_drive_that_is_locked_or_empty_says_which(desk):
    for part, why in (({**PART, "fstype": "crypto_LUKS", "mountpoints": [None]}, "locked"), ({**PART, "fstype": None, "mountpoints": [None]}, "empty")):
        desk.has({**STICK, "children": [part]})
        with pytest.raises(drive.Refused) as e:
            drive.mount("/dev/sda")
        assert e.value.why == why


def test_who_holds_a_folder(tmp_path):
    held = tmp_path / "PHOTOS"
    held.mkdir()
    for pid, name, at in ((11, "krita", held / "a.kra"), (12, "zsh", tmp_path)):
        fd = tmp_path / "proc" / str(pid) / "fd"
        fd.mkdir(parents=True)
        (fd.parent / "comm").write_text(name + "\n")
        os.symlink(at, fd / "3")
    assert drive.holders([str(held)], str(tmp_path / "proc")) == ["krita"]
