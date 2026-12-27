"""What the hardware says about itself, read as you: never root, never a change.

Each check yields (id, status, message, fix). What can't be read is `skipped` with "unknown" in words, so
nothing unread ever looks fine. KUWAI_SYS, KUWAI_PROC and KUWAI_SYSROOT replace /sys, /proc and / in tests.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import distro
import kuwai_gpu_faults as gpu_faults
import kuwai_known_hardware as known_hardware
from kuwai_suite import run

UDISKS = "org.freedesktop.UDisks2"
NVME = UDISKS + ".NVMe.Controller"
ATA = UDISKS + ".Drive.Ata"
WORN_PCT = 80
HOT_SHARE = 0.02
STALE_DAYS = 30
DAY = 86400
WARNINGS = {
    "spare": "its spare space is running out",
    "temperature": "it is too hot",
    "degraded": "it has become unreliable",
    "readonly": "it can only be read now",
    "volatile_mem": "its power-loss protection failed",
    "pmr_readonly": "part of it can only be read now",
}


def sys_dir():
    return Path(os.environ.get("KUWAI_SYS", "/sys"))


def proc_dir():
    return Path(os.environ.get("KUWAI_PROC", "/proc"))


def root_dir():
    return Path(os.environ.get("KUWAI_SYSROOT") or "/")


def text(path):
    try:
        return Path(path).read_text(errors="replace").strip()
    except OSError:
        return ""


def number(path):
    raw = text(path)
    return int(raw) if raw.isdigit() else None


def bus(path, interface, method, *args):
    try:
        done = subprocess.run(["busctl", "--system", "--json=short", "--timeout=5", "call", UDISKS, path, interface, method, *args],
                              stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=8)
        return json.loads(done.stdout)["data"][0] if done.returncode == 0 else None
    except (OSError, subprocess.SubprocessError, ValueError, KeyError, IndexError, TypeError):
        return None


def plain(props):
    return {k: v.get("data") for k, v in props.items() if isinstance(v, dict)} if isinstance(props, dict) else {}


def drives(objects):
    """[(object path, model, interface, its values)] for each drive that keeps health data."""
    out = []
    for path, faces in sorted(objects.items()) if isinstance(objects, dict) else []:
        if not isinstance(faces, dict):
            continue
        face = NVME if NVME in faces else ATA if ATA in faces else None
        if face:
            model = str(plain(faces.get(UDISKS + ".Drive", {})).get("Model") or "Disk").strip()
            out.append((path, model, face, plain(faces[face])))
    return out


def nvme_verdict(model, state, detail):
    if not state.get("SmartUpdated"):
        return ("skipped", f"{model}: health unknown, the drive has not been read yet", "")
    warnings = state.get("SmartCriticalWarning") or []
    if warnings:
        words = ", ".join(WARNINGS.get(w, "it reports a fault") for w in warnings)
        return ("bad", f"{model}: {words}", "Back up this drive now and plan to replace it")
    worn, errors = detail.get("percent_used"), detail.get("media_errors")
    if worn is None or errors is None:
        return ("skipped", f"{model}: no warning from the drive, but its wear is unknown", "")
    if errors:
        return ("warn", f"{model}: {errors} read or write errors, {worn}% of its rated life used", "Keep a backup of this drive")
    if worn >= WORN_PCT:
        return ("warn", f"{model}: {worn}% of its rated life used", "Keep a backup and plan to replace it")
    return ("ok", f"{model}: healthy, {worn}% of its rated life used", "")


def ata_verdict(model, state):
    if not state.get("SmartSupported") or not state.get("SmartEnabled") or not state.get("SmartUpdated"):
        return ("skipped", f"{model}: health unknown, the drive doesn't report it", "")
    if state.get("SmartFailing"):
        return ("bad", f"{model}: the drive says it is failing", "Back up this drive now and plan to replace it")
    sectors = state.get("SmartNumBadSectors")
    if sectors is None or sectors < 0:
        return ("skipped", f"{model}: not failing, but its damaged spots are unknown", "")
    if sectors:
        return ("warn", f"{model}: {sectors} damaged spots", "Keep a backup of this drive")
    return ("ok", f"{model}: healthy", "")


def ssd():
    found = drives(bus("/org/freedesktop/UDisks2", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects"))
    if not found:
        yield ("disk-health", "skipped", "unknown: disk health needs the udisks2 service", distro.install_hint("udisks2"))
    for path, model, face, state in found:
        if face == NVME:
            yield ("disk-health", *nvme_verdict(model, state, plain(bus(path, NVME, "SmartGetAttributes", "a{sv}", "0"))))
        else:
            yield ("disk-health", *ata_verdict(model, state))


def span(seconds):
    for unit, size in (("day", DAY), ("hour", 3600), ("minute", 60)):
        if seconds >= size * 1.5 or (unit == "minute" and seconds >= 60):
            count = round(seconds / size)
            return f"{count} {unit}{'' if count == 1 else 's'}"
    return "under a minute"


def uptime():
    try:
        return float(text(proc_dir() / "uptime").split()[0])
    except (IndexError, ValueError):
        return 0.0


def heat():
    counts, slow = [], []
    for folder in sys_dir().glob("devices/system/cpu/cpu[0-9]*/thermal_throttle"):
        counts += [n for n in (number(folder / f"{part}_throttle_count") for part in ("core", "package")) if n is not None]
        slow += [n for n in (number(folder / f"{part}_throttle_total_time_ms") for part in ("core", "package")) if n is not None]
    if not counts:
        return ("cpu-heat", "skipped", "unknown: this processor doesn't report slowing down for heat", "")
    if not max(counts):
        return ("cpu-heat", "ok", "never slowed down for heat since startup", "")
    up = uptime()
    if not slow or not up:
        return ("cpu-heat", "skipped", f"slowed down for heat {max(counts)} times since startup; for how long is unknown", "")
    held = max(slow) / 1000
    message = f"slowed down for heat for {span(held)} in the {span(up)} since startup"
    if held / up >= HOT_SHARE:
        return ("cpu-heat", "warn", message, "Clear the air vents, and lift the laptop so air gets under it")
    return ("cpu-heat", "ok", message, "")


def firmware(now=None):
    now = now or time.time()
    if not shutil.which("fwupdmgr"):
        return ("firmware", "skipped", "unknown: firmware updates need fwupd", distro.install_hint("fwupd"))
    base = root_dir() / "var/lib/fwupd"
    if not os.access(base, os.R_OK | os.X_OK):
        return ("firmware", "skipped", "unknown: the firmware list can't be read", "")
    times = []
    for path in [*base.glob("metadata/lvfs/*"), *base.glob("remotes.d/lvfs/*")]:
        try:
            times.append(path.stat().st_mtime)
        except OSError:
            continue
    if not times:
        return ("firmware", "warn", "the list of firmware updates was never downloaded, so \"no updates\" means nothing",
                "kuwai firmware")
    age = max(0, now - max(times))
    if age > STALE_DAYS * DAY:
        return ("firmware", "warn", f"the list of firmware updates is {span(age)} old", "kuwai firmware")
    return ("firmware", "ok", "the list of firmware updates is " + (f"{span(age)} old" if age >= DAY else "from today"), "")


def device_of(mount):
    """The block device a mount is on, as the kernel names it; "" when it isn't a plain one."""
    source = ""
    for line in text(proc_dir() / "self/mountinfo").splitlines():
        left, sep, right = line.partition(" - ")
        a, b = left.split(), right.split()
        if sep and len(a) >= 5 and len(b) >= 2 and a[4] == mount:
            source = b[1]
    if not source.startswith("/dev/"):
        return ""
    name = os.path.basename(source)
    block = sys_dir() / "class/block"
    if (block / name).exists():
        return name
    for mapped in block.glob("dm-*"):
        if text(mapped / "dm/name") == name:
            return mapped.name
    return ""


def encrypted(name):
    here = sys_dir() / "class/block" / name
    if text(here / "dm/uuid").startswith("CRYPT-"):
        return True
    try:
        below = sorted(os.listdir(here / "slaves"))
    except OSError:
        return False
    return bool(below) and all(encrypted(part) for part in below)


def encryption():
    name = device_of("/")
    if not name:
        return ("disk-encryption", "skipped", "unknown: the system disk's layout can't be read", "")
    if encrypted(name):
        return ("disk-encryption", "ok", "the system disk is encrypted", "")
    return ("disk-encryption", "warn", "the system disk is not encrypted: whoever has this computer can read it",
            "Choose disk encryption the next time you install the system")


def secure_boot():
    if not (sys_dir() / "firmware/efi").is_dir():
        return ("secure-boot", "skipped", "unknown: this computer did not start through UEFI", "")
    for path in (sys_dir() / "firmware/efi/efivars").glob("SecureBoot-*"):
        try:
            value = path.read_bytes()
        except OSError:
            continue
        if len(value) == 5 and value[4] == 1:
            return ("secure-boot", "ok", "Secure Boot is on", "")
        if len(value) == 5 and value[4] == 0:
            return ("secure-boot", "warn", "Secure Boot is off",
                    "Turning it on before your boot files are signed stops the computer from starting: sign them first")
    return ("secure-boot", "skipped", "unknown: Secure Boot's state can't be read", "")


def tpm():
    chips = sorted((sys_dir() / "class/tpm").glob("tpm[0-9]*"))
    if not chips:
        return ("tpm", "skipped", "no security chip (TPM) found; it may be turned off in the computer's setup screen", "")
    major = text(chips[0] / "tpm_version_major")
    if major not in ("1", "2"):
        return ("tpm", "skipped", "a security chip (TPM) is there; its version is unknown", "")
    return ("tpm", "ok", f"security chip (TPM {'2.0' if major == '2' else '1.2'}) present", "")


def graphics():
    now = time.time()
    return ("graphics-card", *gpu_faults.verdict(gpu_faults.read(), now - uptime(), now))


def nvidia_sleep():
    driver = proc_dir() / "driver/nvidia"
    if not driver.is_dir() and not (sys_dir() / "module/nvidia").is_dir():
        return
    params = dict(re.findall(r"^(\w+):[ \t]*(\S+)", text(driver / "params"), re.M))
    preserve = params.get("PreserveVideoMemoryAllocations")
    notifier = params.get("UseKernelSuspendNotifiers")
    if preserve not in ("0", "1", "2") or notifier not in (None, "0", "1") or (preserve == "2" and notifier is None):
        yield ("nvidia-sleep", "skipped", "NVIDIA sleep settings are unknown", "")
    elif preserve == "0" or (preserve == "2" and notifier == "0"):
        yield ("nvidia-sleep", "warn", "NVIDIA may lose some video memory during sleep",
               "Check the NVIDIA driver settings for saving all video memory")
    elif notifier == "1":
        yield ("nvidia-sleep", "ok", "NVIDIA is set to save video memory through the kernel", "")
    elif not (driver / "suspend").exists():
        yield ("nvidia-sleep", "warn", "NVIDIA needs a sleep interface that is missing",
               "Check the NVIDIA driver’s sleep settings and kernel support")
    else:
        missing = []
        for action in ("suspend", "resume", "hibernate"):
            unit = run(["systemctl", "is-enabled", f"nvidia-{action}.service"], timeout=2)
            if not unit or unit.returncode or unit.stdout.strip() not in ("enabled", "enabled-runtime"):
                missing.append(action)
        if missing:
            yield ("nvidia-sleep", "warn", "Cannot confirm NVIDIA sleep services for " + ", ".join(missing),
                   "Check the NVIDIA sleep services or use kernel suspend notifiers if the driver supports them")
        else:
            yield ("nvidia-sleep", "ok", "NVIDIA sleep services are enabled", "")


def known():
    yield from known_hardware.checks(known_hardware.places(root_dir(), sys=sys_dir(), proc=proc_dir()))


def checks():
    yield graphics()
    yield from nvidia_sleep()
    yield from known()
    yield from ssd()
    yield heat()
    yield firmware()
    yield encryption()
    yield secure_boot()
    yield tpm()


def touchpads():
    count = 0
    for event in sys_dir().glob("class/input/event*/dev"):
        dev = text(event)
        if re.fullmatch(r"[0-9]+:[0-9]+", dev):
            tags = text(root_dir() / "run/udev/data" / ("c" + dev)).splitlines()
            count += "E:ID_INPUT_TOUCHPAD=1" in tags
    return count


def inputs():
    lid = any(proc_dir().glob("acpi/button/lid/*/state")) or any(
        text(p) == "Lid Switch" for p in sys_dir().glob("class/input/input*/name"))
    return {"lid": lid, "touchpads": touchpads()}


def hardware_preview(monitors):
    vendors = {"0x8086": "Intel", "0x1002": "AMD", "0x10de": "NVIDIA"}
    root = sys_dir() / "class"
    cards = sorted(vendors.get(text(p / "device/vendor"), "other")
                   for p in root.glob("drm/card*") if re.fullmatch(r"card[0-9]+", p.name))
    batteries = sum(text(p / "type") == "Battery" and text(p / "scope") != "Device"
                    and text(p / "present") != "0" for p in root.glob("power_supply/*"))
    cpu = text(proc_dir() / "cpuinfo")
    threads = len(re.findall(r"^processor\s*:", cpu, re.M))
    power = text(sys_dir() / "devices/system/cpu/cpu0/cpufreq/scaling_driver")
    screens = []
    if isinstance(monitors, list):
        for m in monitors[:16]:
            if not isinstance(m, dict) or m.get("disabled"):
                continue
            w, h, scale = (m.get(k) for k in ("width", "height", "scale"))
            if not all(type(v) is int and 0 < v <= 32768 for v in (w, h)):
                continue
            if type(scale) not in (int, float) or not 0.25 <= scale <= 8:
                continue
            if m.get("transform") in (1, 3, 5, 7):
                w, h = h, w
            screens.append(f"{w}×{h} @{scale:.2f}")
    return {
        "graphics": cards or ["unknown"],
        "renderer": {"amd": "AMD", "intel": "Intel", "nvidia": "NVIDIA"}.get(os.getenv("KUWAI_GPU_PRIMARY"), "unknown"),
        "threads": threads or "unknown",
        "frequency": power if power in {"amd-pstate", "amd-pstate-epp", "intel_pstate", "intel_cpufreq", "acpi-cpufreq"} else "unknown",
        "displays": sorted(screens) or ["unknown"],
        "batteries": batteries,
        "backlights": len(list(root.glob("backlight/*"))),
        **inputs(),
        "bluetooth": any(root.glob("bluetooth/hci*")),
        "wifi": any(root.glob("net/*/wireless")) or any(root.glob("ieee80211/phy*")),
    }
