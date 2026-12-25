"""lib/known-hardware.json: each rule finds its own machine and no other, and what it offers can be taken back.

Every machine is a made-up folder with the files Linux would show; nothing reads or changes the computer the tests run on."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_known_hardware as known

RULES = {rule["id"]: rule for rule in known.load()}
TUNE = ROOT / "system/tune/install"
SWAPS = "Filename\t\t\t\tType\t\tSize\t\tUsed\t\tPriority\n"


class Machine:
    def __init__(self, base):
        self.root = base
        self.count = 0
        self.put("proc/cpuinfo", "vendor_id\t: AuthenticAMD\ncpu family\t: 25\nmodel\t\t: 80\n")
        self.put("proc/meminfo", "MemTotal:       32000000 kB\n")
        self.put("proc/swaps", SWAPS + "/dev/zram0 partition\t8000000\t0\t100\n")
        self.put("proc/cmdline", "root=UUID=0 rw quiet\n")
        self.kernel("linux")
        self.package("linux")

    def put(self, path, words=""):
        path = self.root / path
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(words)
        return self

    def pci(self, device, kind="0x028000", driver="", network=True):
        self.count += 1
        base = f"sys/bus/pci/devices/0000:{self.count:02x}:00.0"
        vendor, product = device.split(":")
        self.put(f"{base}/vendor", f"0x{vendor}\n").put(f"{base}/device", f"0x{product}\n").put(f"{base}/class", kind + "\n")
        if driver:
            (self.root / f"sys/bus/pci/drivers/{driver}").mkdir(parents=True, exist_ok=True)
            (self.root / base / "driver").symlink_to(self.root / f"sys/bus/pci/drivers/{driver}")
        if network and kind.startswith("0x02"):
            (self.root / base / "net/wlan0").mkdir(parents=True)
        return self

    def dmi(self, vendor, name, family=""):
        for field, words in (("sys_vendor", vendor), ("product_name", name), ("product_family", family)):
            self.put(f"sys/class/dmi/id/{field}", words + "\n")
        return self

    def package(self, *names):
        for name in names:
            self.put(f"var/lib/pacman/local/{name}-1:2.3-4/desc")
        return self

    def kernel(self, name):
        return self.put(f"usr/lib/modules/7.3-{name}/pkgbase", name + "\n")

    def param(self, module, name, value):
        return self.put(f"sys/module/{module}/parameters/{name}", value + "\n")

    def cpu(self, model):
        return self.put("proc/cpuinfo", f"vendor_id\t: GenuineIntel\ncpu family\t: 6\nmodel\t\t: {model}\nmodel name\t: Intel\n")

    def laptop(self):
        return self.put("sys/class/power_supply/BAT0/type", "Battery\n")

    def started_with(self, words):
        return self.put("proc/cmdline", f"root=UUID=0 rw {words}\n")

    def ids(self):
        return [item["id"] for item in known.findings(known.places(self.root))]


@pytest.fixture
def pc(tmp_path):
    return Machine(tmp_path / "pc")


INTEL, AMD, NVIDIA = "8086:9a49", "1002:1681", "10de:28e1"
VGA = "0x030000"
D3_OFF = "Runtime D3 status:          Disabled by default\nVideo Memory:               Active\n"


def memory(pc, kib=7900000, swaps=SWAPS):
    return pc.put("proc/meminfo", f"MemTotal:       {kib} kB\n").put("proc/swaps", swaps)


def hybrid(pc, status=D3_OFF, other="i915"):
    pc.pci(INTEL, VGA, other).pci(NVIDIA, VGA, "nvidia")
    return pc.put("proc/driver/nvidia/gpus/0000:02:00.0/power", status)


def apple_keys(pc, name="Apple Inc. Magic Keyboard", mode="3"):
    return pc.put("sys/bus/hid/drivers/apple/0003:05AC:029C.0001/uevent", f"DRIVER=apple\nHID_ID=0003:000005AC:0000029C\nHID_NAME={name}\n").param("hid_apple", "fnmode", mode)


def panel(pc, backlight=False, status="connected"):
    pc.laptop().put("sys/class/drm/card1-eDP-1/status", status + "\n")
    return pc.put("sys/class/backlight/amdgpu_bl1/brightness", "9\n") if backlight else pc


def usb(pc, vendor):
    return pc.put("sys/bus/usb/devices/3-1/idVendor", vendor + "\n")


FITS = {
    "low-memory": memory,
    "nvidia-driver": lambda pc: pc.pci(NVIDIA, VGA, "nouveau"),
    "nvidia-idle": lambda pc: hybrid(pc).laptop(),
    "nvidia-older": lambda pc: pc.pci("10de:1c8d", "0x030200", "nouveau"),
    "video-older-intel": lambda pc: pc.cpu(60).pci("8086:0416", VGA, "i915"),
    "sound-firmware": lambda pc: pc.pci("8086:51c8", "0x040100", "sof-audio-pci-intel-tgl"),
    "camera-intel": lambda pc: pc.pci("8086:465d", "0x048000", "intel-ipu6"),
    "camera-mac": lambda pc: pc.pci("14e4:1570", "0x048000"),
    "wifi-broadcom": lambda pc: pc.pci("14e4:43a0", network=False),
    "wifi-marvell": lambda pc: pc.pci("11ab:2b38", "0x020000", "mwifiex_pcie", network=False),
    "wifi-region": lambda pc: pc.pci("17cb:1103", driver="ath11k_pci").param("cfg80211", "ieee80211_regdom", "00"),
    "wifi-mac-password": lambda pc: pc.dmi("Apple Inc.", "MacBookPro11,4").param("brcmfmac", "feature_disable", "0"),
    "wifi-mediatek-slow": lambda pc: pc.param("mt7921e", "disable_aspm", "N"),
    "wifi-intel-7": lambda pc: pc.pci("8086:272b", driver="iwlwifi").param("iwlwifi", "disable_11be", "N"),
    "bluetooth-mediatek": lambda pc: pc.pci("14c3:7925", driver="mt7925e"),
    "touchpad-synaptics": lambda pc: pc.put("sys/class/input/input7/name", "SynPS/2 Synaptics TouchPad\n"),
    "keyboard-apple": apple_keys,
    "screen-brightness": panel,
    "screen-asus-b9406": lambda pc: pc.pci("8086:b080", VGA, "xe").dmi("ASUSTeK COMPUTER INC.", "ASUS ExpertBook B9406CAA"),
    "screen-asus-ux5406aa": lambda pc: pc.pci("8086:b080", VGA, "xe").dmi("ASUSTeK COMPUTER INC.", "Zenbook S14 UX5406AA_UX5406AA"),
    "sleep-hp-zbook": lambda pc: pc.dmi("HP", "HP ZBook Ultra G3a 16 inch Mobile Workstation PC"),
    "dock-displaylink": lambda pc: usb(pc, "17e9"),
    "surface": lambda pc: pc.dmi("Microsoft Corporation", "Surface Laptop 5"),
    "mac-t2": lambda pc: pc.pci("106b:1801", "0x088000"),
    "asus-rog": lambda pc: pc.dmi("ASUSTeK COMPUTER INC.", "ROG Zephyrus G14 GA403UV", "ROG Zephyrus G14"),
}
MISSES = {
    "low-memory": [lambda pc: memory(pc, kib=12000000), lambda pc: memory(pc, swaps=SWAPS + "/dev/sda2 partition\t4000000\t0\t-1\n")],
    "nvidia-driver": [lambda pc: pc.pci(NVIDIA, VGA, "nvidia"), lambda pc: pc.pci(NVIDIA, VGA, "vfio-pci"), lambda pc: pc.pci("10de:22be", "0x040300", "snd_hda_intel"),
                      lambda pc: pc.pci(NVIDIA, VGA).package("nvidia-open")],
    "nvidia-idle": [lambda pc: hybrid(pc), lambda pc: hybrid(pc, D3_OFF.replace("Disabled by default", "Enabled (fine-grained)")).laptop(),
                    lambda pc: pc.laptop().pci(NVIDIA, VGA, "nvidia").put("proc/driver/nvidia/gpus/0000:01:00.0/power", D3_OFF)],
    "nvidia-older": [lambda pc: pc.pci("10de:1c8d", VGA, "nvidia"), lambda pc: pc.pci("10de:1184", VGA, "nouveau"), lambda pc: pc.pci("10de:1c8d", VGA).package("nvidia-580xx-dkms")],
    "video-older-intel": [lambda pc: pc.cpu(154).pci("8086:46a6", VGA, "i915"), lambda pc: pc.cpu(60).pci(AMD, VGA, "amdgpu"),
                          lambda pc: pc.cpu(60).pci("8086:0416", VGA, "i915").package("libva-intel-driver")],
    "sound-firmware": [lambda pc: pc.pci("8086:7a50", "0x040100", "snd_hda_intel"), lambda pc: pc.pci("8086:1c20", "0x040300"),
                       lambda pc: pc.pci("8086:51c8", "0x040100", "sof-audio-pci-intel-tgl").package("sof-firmware")],
    "camera-intel": [lambda pc: pc.pci("8086:465d", "0x048000", "intel-ipu6").package("pipewire-libcamera"), lambda pc: pc.pci("8086:465d", "0x048000")],
    "camera-mac": [lambda pc: pc.pci("14e4:1570", "0x048000", "facetimehd")],
    "wifi-broadcom": [lambda pc: pc.pci("14e4:43a0", driver="wl"), lambda pc: pc.pci("14e4:43ba", network=False)],
    "wifi-marvell": [lambda pc: pc.pci("11ab:2b38", network=False).package("linux-firmware-marvell")],
    "wifi-region": [lambda pc: pc.pci("8086:7a70", driver="iwlwifi").param("cfg80211", "ieee80211_regdom", "00"),
                    lambda pc: FITS["wifi-region"](pc).param("cfg80211", "ieee80211_regdom", "DE"),
                    lambda pc: FITS["wifi-region"](pc).put("etc/conf.d/wireless-regdom", '#WIRELESS_REGDOM="AT"\nWIRELESS_REGDOM="DE"\n'),
                    lambda pc: FITS["wifi-region"](pc).put("etc/modprobe.d/kuwai-regdom.conf", "options cfg80211 ieee80211_regdom=DE\n")],
    "wifi-mac-password": [lambda pc: pc.dmi("Dell Inc.", "XPS 13").param("brcmfmac", "feature_disable", "0"),
                          lambda pc: pc.dmi("Apple Inc.", "MacBookPro11,4").param("brcmfmac", "feature_disable", "532480")],
    "wifi-mediatek-slow": [lambda pc: pc.param("mt7921e", "disable_aspm", "Y")],
    "wifi-intel-7": [lambda pc: pc.pci("8086:272b", driver="iwlwifi").param("iwlwifi", "disable_11be", "Y"), lambda pc: pc.pci("8086:7a70", driver="iwlwifi").param("iwlwifi", "disable_11be", "N")],
    "bluetooth-mediatek": [lambda pc: pc.pci("14c3:7925", driver="mt7925e").put("sys/class/bluetooth/hci0/uevent"), lambda pc: pc.pci("14c3:7961", driver="mt7921e")],
    "touchpad-synaptics": [lambda pc: pc.put("sys/class/input/input7/name", "Synaptics TM3276-022\n"), lambda pc: FITS["touchpad-synaptics"](pc).started_with("psmouse.synaptics_intertouch=1")],
    "keyboard-apple": [lambda pc: apple_keys(pc, "Keychron K2"), lambda pc: apple_keys(pc, mode="2"), lambda pc: pc.param("hid_apple", "fnmode", "3")],
    "screen-brightness": [lambda pc: panel(pc, backlight=True), lambda pc: panel(pc, status="disconnected"), lambda pc: pc.put("sys/class/drm/card1-eDP-1/status", "connected\n")],
    "screen-asus-b9406": [lambda pc: FITS["screen-asus-b9406"](pc).started_with("xe.enable_dpcd_backlight=1 xe.enable_panel_replay=0"),
                          lambda pc: pc.pci(INTEL, VGA, "i915").dmi("ASUSTeK COMPUTER INC.", "ASUS ExpertBook B9403CVAR")],
    "screen-asus-ux5406aa": [lambda pc: FITS["screen-asus-ux5406aa"](pc).started_with("xe.enable_dpcd_backlight=1"),
                             lambda pc: pc.pci("8086:64a0", VGA, "xe").dmi("ASUSTeK COMPUTER INC.", "ASUS Zenbook S 14 UX5406SA")],
    "sleep-hp-zbook": [lambda pc: pc.dmi("HP", "HP ZBook Ultra G1a 14 inch"), lambda pc: FITS["sleep-hp-zbook"](pc).started_with("iommu.passthrough=1")],
    "dock-displaylink": [lambda pc: usb(pc, "046d"), lambda pc: usb(pc, "17e9").put("sys/module/evdi/refcnt", "1\n")],
    "surface": [lambda pc: pc.dmi("Microsoft Corporation", "Virtual Machine"), lambda pc: pc.dmi("Microsoft Corporation", "Surface Laptop 5").kernel("linux-surface")],
    "mac-t2": [lambda pc: pc.pci("106b:1801", "0x088000").kernel("linux-t2"), lambda pc: pc.dmi("Apple Inc.", "MacBookPro11,4")],
    "asus-rog": [lambda pc: pc.dmi("ASUSTeK COMPUTER INC.", "ASUS TUF Gaming A15", "ASUS TUF Gaming A15"), lambda pc: FITS["asus-rog"](pc).package("asusctl")],
}


def test_every_rule_has_a_machine_that_fits_and_one_that_does_not():
    assert set(RULES) == set(FITS) == set(MISSES)
    assert len(RULES) == len(known.load())


@pytest.mark.parametrize("name", FITS)
def test_a_rule_finds_its_machine_and_no_other_rule_speaks(pc, name):
    FITS[name](pc)
    assert pc.ids() == [name]


@pytest.mark.parametrize("name,number", [(name, i) for name, cases in MISSES.items() for i in range(len(cases))])
def test_a_rule_stays_quiet_on_a_machine_that_only_looks_alike(pc, name, number):
    MISSES[name][number](pc)
    assert name not in pc.ids()


def test_an_unknown_machine_gets_nothing(pc, tmp_path):
    pc.dmi("Somebody Ltd.", "Model 1").pci(AMD, VGA, "amdgpu").pci("10ec:8852", driver="rtw89_8852be").laptop()
    pc.put("sys/class/backlight/amdgpu_bl1/brightness", "9\n")
    assert pc.ids() == []
    assert known.findings(known.places(tmp_path / "empty")) == []
    assert list(known.checks(known.places(pc.root))) == [("known-hardware", "ok", "none of the hardware problems kuwai knows about shows here", "")]


def test_unreadable_values_match_nothing(pc):
    pc.pci("zz:zz", VGA).put("proc/meminfo", "MemTotal: many\n").put("proc/cpuinfo", "\x00\x00").put("sys/bus/pci/devices/broken/vendor", "")
    assert pc.ids() == []


def test_looking_changes_no_file(pc):
    for build in FITS.values():
        build(pc)
    before = {p: (p.lstat().st_mtime_ns, p.is_file() and p.read_bytes()) for p in pc.root.rglob("*")}
    assert len(pc.ids()) > 5
    assert before == {p: (p.lstat().st_mtime_ns, p.is_file() and p.read_bytes()) for p in pc.root.rglob("*")}


def test_without_a_package_list_no_package_is_offered(tmp_path):
    pc = Machine(tmp_path / "pc")
    where = known.places(pc.root, pkgs=tmp_path / "none")
    FITS["sound-firmware"](pc)
    assert known.findings(where) == []


@pytest.mark.parametrize("name", RULES)
def test_a_rule_is_complete_and_says_where_it_comes_from(name):
    rule = RULES[name]
    assert set(rule) <= {"id", "when", "unless", "found", "packages", "tune", "advice", "seen", "proof", "undo", "source"}
    assert rule["when"] and rule["found"].endswith(".") and rule["undo"]
    assert rule.get("packages") or rule.get("tune") or rule.get("advice")
    assert rule["proof"] in (known.OURS, known.REPORTED)
    assert rule["source"] and all(re.fullmatch(r"https://\S+|omarchy:install/\S+\.sh", s) for s in rule["source"])
    assert all(re.fullmatch(r"HEADERS|[a-z0-9][a-z0-9._+-]*", p) for p in rule.get("packages", []))
    said = " ".join([rule["found"], rule.get("advice", ""), rule["undo"]])
    assert not re.search(r"kuwai-[a-z]|\n|\t|—", said)
    assert f"| `{name}` |" in (ROOT / "docs/HARDWARE.md").read_text()


def test_a_rule_we_never_tested_says_so_and_changes_no_setting():
    for rule in RULES.values():
        if rule["proof"] == known.REPORTED:
            assert "tune" not in rule
    assert sorted(r["id"] for r in RULES.values() if r["proof"] == known.OURS) == ["low-memory", "nvidia-driver", "nvidia-idle"]


def test_doctor_words(pc):
    memory(pc)
    [row] = known.checks(known.places(pc.root))
    assert row[:2] == ("low-memory", "warn") and known.UNTESTED not in row[2]
    assert row[3].startswith("sudo pacman -S --needed zram-generator; then kuwai system tune --only zram (")
    memory(pc, kib=32000000)
    apple_keys(pc)
    first, last = known.checks(known.places(pc.root))
    assert first[:2] == ("keyboard-apple", "ok") and first[2].endswith(known.UNTESTED) and last[0] == "known-hardware"


def test_headers_are_named_for_every_kernel(pc):
    pc.kernel("linux-lts").pci(NVIDIA, VGA).package("linux-headers")
    [item] = known.findings(known.places(pc.root))
    assert item["packages"] == ["nvidia-open-dkms", "nvidia-utils", "linux-lts-headers"]


def tune(pc, *args):
    r = subprocess.run([str(TUNE), "--root", str(pc.root), *args], env={"PATH": os.environ["PATH"], "HOME": str(pc.root.parent)},
                       capture_output=True, text=True, timeout=60, stdin=subprocess.DEVNULL)
    assert r.returncode == 0, r.stdout + r.stderr
    return r.stdout


@pytest.mark.parametrize("name", [n for n, r in RULES.items() if "tune" in r])
def test_a_setting_can_be_looked_at_put_in_and_taken_back(pc, name):
    FITS[name](pc).put("usr/lib/systemd/system-generators/zram-generator").package("zram-generator")
    assert pc.ids() == [name]
    part = RULES[name]["tune"]
    files = lambda: {str(p.relative_to(pc.root)): p.read_bytes() for p in pc.root.rglob("*") if p.is_file() and "var/lib/kuwai" not in str(p)}
    before = files()
    assert re.search(rf"^{part} +applies", tune(pc, "--list"), re.M)
    assert "would:" in tune(pc, "--only", part, "--dry-run") and files() == before
    tune(pc, "--only", part, "--no-initramfs")
    assert set(files()) > set(before) and pc.ids() == []
    tune(pc, "--only", part, "--undo", "--no-initramfs")
    assert files() == before and pc.ids() == [name]


def hw(pc, *args):
    env = {"PATH": "/usr/bin:/bin", "HOME": str(pc.root.parent), "KUWAI_HW_ROOT": str(pc.root), "KUWAI_HW_SYSFS": str(pc.root / "sys"),
           "KUWAI_HW_PROC": str(pc.root / "proc"), "KUWAI_HW_ETC": str(pc.root / "etc"), "KUWAI_HW_MODULES": str(pc.root / "usr/lib/modules"),
           "KUWAI_HW_ZONEINFO": str(pc.root / "zoneinfo")}
    return subprocess.run([str(a) for a in args], env=env | {"KUWAI_PKG_QUEUE_FILE": str(pc.root.parent / "queue"), "KUWAI_SUMMARY_FILE": str(pc.root.parent / "summary")},
                          capture_output=True, text=True, timeout=30, stdin=subprocess.DEVNULL)


def test_the_installer_adds_what_we_tested_and_only_mentions_the_rest(pc):
    memory(pc).pci("8086:465d", "0x048000", "intel-ipu6").pci("8086:51c8", "0x040100", "sof-audio-pci-intel-tgl")
    r = hw(pc, ROOT / "install/hardware/known.sh")
    assert r.returncode == 0, r.stderr
    assert (pc.root.parent / "queue").read_text().split() == ["zram-generator"]
    assert "pipewire-libcamera" in r.stdout and known.UNTESTED in r.stdout
    assert "sound chip" not in r.stdout
    summary = (pc.root.parent / "summary").read_text()
    assert "installed\tfor this computer: zram-generator" in summary and "note\tThis laptop's built-in camera" in summary


def test_the_installer_is_quiet_on_an_unknown_machine(pc):
    r = hw(pc, ROOT / "install/hardware/known.sh")
    assert r.returncode == 0 and "none that need anything more" in r.stdout
    assert not (pc.root.parent / "queue").exists() and not (pc.root.parent / "summary").exists()


def test_the_short_list_after_an_update_holds_only_what_shows_now(pc):
    apple_keys(pc)
    assert hw(pc, ROOT / "bin/kuwai-hw", "known", "--seen").stdout == ""
    assert hw(pc, ROOT / "bin/kuwai-hw", "known").stdout.startswith("note\tkeyboard-apple\t-\t")
    memory(pc)
    assert hw(pc, ROOT / "bin/kuwai-hw", "known", "--seen").stdout == RULES["low-memory"]["found"] + "\n"


def test_the_rules_are_valid_json_with_one_list():
    assert list(json.loads(known.RULES.read_text())) == ["rules"]
