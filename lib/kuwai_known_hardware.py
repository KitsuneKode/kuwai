"""Known hardware problems: which rules in known-hardware.json fit this computer.

It reads files and changes nothing. A path in a rule starts with the folder it is under (sys:, proc:, etc:,
modules:, pkgs: or tuned:), so tests can point each one at a made-up machine. A rule that can't be read fits nothing.
"""
import glob
import json
import os
import re
from pathlib import Path

RULES = Path(__file__).resolve().with_name("known-hardware.json")
OURS, REPORTED = "ours", "reported"
UNTESTED = "Reported by others, not tested by us."


def load(path=RULES):
    return json.loads(Path(path).read_text())["rules"]


def text(path):
    try:
        return Path(path).read_text(errors="replace").strip()
    except OSError:
        return ""


def places(root="/", **moved):
    root = Path(root)
    base = {"sys": root / "sys", "proc": root / "proc", "etc": root / "etc", "modules": root / "usr/lib/modules",
            "pkgs": root / "var/lib/pacman/local", "tuned": root / "var/lib/kuwai/tune"}
    return base | {name: Path(path) for name, path in moved.items() if path}


class Computer:
    def __init__(self, where):
        self.where = where

    def files(self, pattern):
        place, _, rest = pattern.partition(":")
        return sorted(glob.glob(glob.escape(str(self.where[place])) + "/" + rest))

    def says(self, wanted):
        return all(any(re.search(regex, text(path), re.M) for path in self.files(pattern)) for pattern, regex in wanted.items())

    def exists(self, patterns):
        return all(self.files(pattern) for pattern in patterns)

    def missing(self, patterns):
        return not any(self.files(pattern) for pattern in patterns)

    def pci(self, wanted):
        return any(self.is_device(Path(path), wanted) for path in self.files("sys:bus/pci/devices/*"))

    def is_device(self, path, wanted):
        vendor, device, kind = (text(path / name).lower().removeprefix("0x") for name in ("vendor", "device", "class"))
        if not vendor or not device:
            return False
        link = path / "driver"
        driver = os.path.basename(os.readlink(link)) if link.is_symlink() else ""
        network = (path / "net").is_dir()
        low, high = (int(edge, 16) for edge in wanted.get("devices", ["0", "ffff"]))
        return (f"{vendor}:{device}" in wanted.get("ids", [f"{vendor}:{device}"])
                and vendor == wanted.get("vendor", vendor)
                and low <= int(device, 16) <= high
                and kind.startswith(tuple(wanted.get("class", [""])))
                and driver in wanted.get("driver", [driver])
                and driver not in wanted.get("driver_not", [])
                and wanted.get("network", network) == network)

    def cpu(self, wanted):
        info = text(self.where["proc"] / "cpuinfo")
        model = re.search(r"^model\s*:\s*(\d+)", info, re.M)
        family = re.search(r"^cpu family\s*:\s*(\d+)", info, re.M)
        return bool(model and family) and wanted["vendor"] in info and int(family[1]) == wanted["family"] and int(model[1]) in wanted["models"]

    def memory_below_gib(self, limit):
        total = re.search(r"^MemTotal:\s*(\d+) kB", text(self.where["proc"] / "meminfo"), re.M)
        return bool(total) and 0 < int(total[1]) < limit * 1024 * 1024

    def laptop(self, wanted):
        built_in = any(text(Path(p) / "type") == "Battery" and text(Path(p) / "scope") != "Device" for p in self.files("sys:class/power_supply/*"))
        return built_in == wanted

    def fits(self, conditions):
        return bool(conditions) and all(getattr(self, name)(wanted) for name, wanted in conditions.items())

    def packages(self):
        try:
            return {entry.name.rsplit("-", 2)[0] for entry in self.where["pkgs"].iterdir() if entry.is_dir()}
        except OSError:
            return None

    def kernels(self):
        return sorted({name for path in self.files("modules:*/pkgbase") if re.fullmatch(r"[a-z0-9][a-z0-9._+-]*", name := text(path))})


def findings(where, rules=None):
    computer = Computer(where)
    installed = computer.packages()
    found = []
    for rule in load() if rules is None else rules:
        try:
            if not computer.fits(rule["when"]) or any(computer.fits(case) for case in rule.get("unless", [])):
                continue
        except (KeyError, TypeError, ValueError, AttributeError, OSError, re.error):
            continue
        wanted = [name for entry in rule.get("packages", []) for name in ([f"{k}-headers" for k in computer.kernels()] if entry == "HEADERS" else [entry])]
        needed = [name for name in wanted if name not in (installed or ())]
        if wanted and (installed is None or not (needed or rule.get("tune"))):
            continue
        found.append({"id": rule["id"], "found": rule["found"], "packages": needed, "tune": rule.get("tune", ""), "advice": rule.get("advice", ""),
                      "undo": rule["undo"], "seen": rule["seen"], "tested": rule["proof"] == OURS})
    return found


def advice(item):
    steps = []
    if item["packages"]:
        steps.append("sudo pacman -S --needed " + " ".join(item["packages"]))
    if item["tune"]:
        steps.append(f"kuwai system tune --only {item['tune']} (add --dry-run to only look, --undo to take it back)")
    if item["advice"]:
        steps.append(item["advice"])
    return "; then ".join(steps)


def message(item):
    return item["found"] + ("" if item["tested"] else " " + UNTESTED)


def checks(where):
    try:
        items = findings(where)
    except (OSError, ValueError, KeyError):
        yield ("known-hardware", "skipped", "unknown: kuwai's list of known hardware problems can't be read", "")
        return
    for item in items:
        yield (item["id"], "warn" if item["seen"] else "ok", message(item), advice(item))
    if not any(item["seen"] for item in items):
        yield ("known-hardware", "ok", "none of the hardware problems kuwai knows about shows here", "")


def plan(items):
    """For the installers, one row per finding: what may happen, the packages or -, what was found, what to do."""
    for item in items:
        kind = "install" if item["tested"] and item["packages"] else "suggest" if item["seen"] else "note"
        yield (kind, item["id"], " ".join(item["packages"]) or "-", message(item), advice(item))
