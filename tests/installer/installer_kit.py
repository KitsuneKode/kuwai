"""Fixtures for the installer tests: fake machines (sysfs, proc, etc) and fake pacman, sudo and systemctl.

Nothing here reaches the host: every helper the installer runs is a fake on PATH that logs its arguments,
and the hardware probe reads a folder the test built."""
import os
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BIN = ROOT / "bin"
INSTALL = ROOT / "install"


def write(path, text=""):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    return path


class Machine:
    def __init__(self, base):
        self.base = Path(base)
        self.sys = self.base / "sys"
        self.proc = self.base / "proc"
        self.etc = self.base / "etc"
        self.zoneinfo = self.base / "usr/share/zoneinfo"
        self.modules = self.base / "usr/lib/modules"
        for d in (self.sys, self.proc, self.etc, self.zoneinfo, self.modules):
            d.mkdir(parents=True, exist_ok=True)
        write(self.proc / "cpuinfo", "vendor_id\t: GenuineIntel\nflags\t\t: fpu vme\n")
        write(self.etc / "os-release", 'NAME="Arch Linux"\nID=arch\n')

    def gpu(self, slot, vendor, device, cls="0x030000"):
        d = self.sys / "bus/pci/devices" / slot
        write(d / "class", cls + "\n")
        write(d / "vendor", f"0x{vendor}\n")
        write(d / "device", f"0x{device}\n")
        return self

    def cpu(self, vendor, hypervisor=False):
        flags = "fpu vme" + (" hypervisor" if hypervisor else "")
        write(self.proc / "cpuinfo", f"vendor_id\t: {vendor}\nflags\t\t: {flags}\n")
        return self

    def battery(self):
        write(self.sys / "class/power_supply/BAT0/type", "Battery\n")
        return self

    def chassis(self, kind):
        write(self.sys / "class/dmi/id/chassis_type", f"{kind}\n")
        return self

    def dmi(self, vendor, product=""):
        write(self.sys / "class/dmi/id/sys_vendor", vendor + "\n")
        write(self.sys / "class/dmi/id/product_name", product + "\n")
        return self

    def usb(self, name, vendor, product):
        write(self.sys / "bus/usb/devices" / name / "idVendor", vendor + "\n")
        write(self.sys / "bus/usb/devices" / name / "idProduct", product + "\n")
        return self

    def display(self, connector, status="connected"):
        write(self.sys / "class/drm" / f"card1-{connector}" / "status", status + "\n")
        return self

    def wifi(self):
        (self.sys / "class/net/wlan0/wireless").mkdir(parents=True, exist_ok=True)
        return self

    def timezone(self, zone, country, alias=None):
        link = self.etc / "localtime"
        if link.exists() or link.is_symlink():
            link.unlink()
        os.symlink(f"/usr/share/zoneinfo/{alias or zone}", link)
        write(self.zoneinfo / "zone1970.tab", f"# comment\n{country}\t+0000+00000\t{zone}\n")
        if alias:
            write(self.zoneinfo / "tzdata.zi", f"L {zone} {alias}\n")
        return self

    def kernel(self, release, pkgbase):
        write(self.modules / release / "pkgbase", pkgbase + "\n")
        return self

    def env(self):
        return {"KUWAI_HW_ROOT": str(self.base), "KUWAI_HW_SYSFS": str(self.sys), "KUWAI_HW_PROC": str(self.proc), "KUWAI_HW_ETC": str(self.etc),
                "KUWAI_HW_ZONEINFO": str(self.zoneinfo), "KUWAI_HW_MODULES": str(self.modules)}


FAKE_PACMAN = r"""#!/bin/sh
printf '%s\n' "$*" >> "$FAKE_LOG/pacman"
case " $* " in
    *" -Qq "*) cat "$FAKE_LOG/installed" 2>/dev/null; exit 0 ;;
    *" -Si "*)
        for a in "$@"; do
            [ -f "$FAKE_LOG/si-$a" ] && cat "$FAKE_LOG/si-$a"
        done
        exit 0 ;;
esac
exit 0
"""

LOGGER = r"""#!/bin/sh
printf '%s\n' "$*" >> "$FAKE_LOG/{name}"
exit {rc}
"""


class Fakes:
    def __init__(self, base):
        self.bin = Path(base) / "fakebin"
        self.log = Path(base) / "fakelog"
        self.bin.mkdir(parents=True)
        self.log.mkdir(parents=True)
        self.tool("pacman", FAKE_PACMAN)
        for name, rc in (("sudo", 1), ("systemctl", 1), ("gum", 1), ("mkinitcpio", 0), ("limine-update", 0),
                         ("plymouth-set-default-theme", 0), ("notify-send", 0), ("gsettings", 0), ("voxtype", 0)):
            self.tool(name, LOGGER.replace("{name}", name).replace("{rc}", str(rc)))

    def tool(self, name, text):
        p = self.bin / name
        p.write_text(text)
        p.chmod(0o755)
        return p

    def installed(self, *pkgs):
        (self.log / "installed").write_text("".join(f"{p}\n" for p in pkgs))

    def repo(self, name, url="https://example.invalid", conflicts="None"):
        (self.log / f"si-{name}").write_text(
            f"Repository      : extra\nName            : {name}\nURL             : {url}\nConflicts With  : {conflicts}\n\n")

    def calls(self, name):
        p = self.log / name
        return p.read_text().splitlines() if p.exists() else []


def base_env(fakes, home, **extra):
    env = {
        "PATH": f"{fakes.bin}:/usr/bin:/bin",
        "HOME": str(home),
        "LANG": "C.UTF-8",
        "FAKE_LOG": str(fakes.log),
        "XDG_RUNTIME_DIR": os.environ.get("XDG_RUNTIME_DIR", str(home / "runtime")),
        "DBUS_SESSION_BUS_ADDRESS": os.environ.get("DBUS_SESSION_BUS_ADDRESS", "unix:path=/nonexistent"),
        "DBUS_SYSTEM_BUS_ADDRESS": os.environ.get("DBUS_SYSTEM_BUS_ADDRESS", "unix:path=/nonexistent"),
    }
    env.update({k: str(v) for k, v in extra.items()})
    return env


def run(cmd, env, timeout=120, **kw):
    return subprocess.run([str(c) for c in cmd], env=env, capture_output=True, text=True, timeout=timeout,
                          stdin=subprocess.DEVNULL, **kw)


import pytest


@pytest.fixture
def machine(tmp_path):
    return Machine(tmp_path / "machine")


@pytest.fixture
def fakes(tmp_path):
    return Fakes(tmp_path)
