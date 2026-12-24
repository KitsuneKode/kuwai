"""Why is my computer slow? A few seconds of looking, one likeliest cause, one thing to do about it.

Runs only while somebody asks. A program is named only when it led in every reading of the look,
never on one. What the desktop notices by itself (memory running short, heat) is noted as it
happens, and shown here with the times somebody looked.
"""
import fcntl
import json
import os
from pathlib import Path
import re
import tempfile
import time

LOOKS = 4
EVERY_S = 1.2
KEEP = 20
AGAIN_S = 1800
LOW_POWER = ("low-power", "quiet", "power-saver")
BROWSERS = ("zen", "firefox", "chrome", "chromium", "brave", "vivaldi", "librewolf", "helium", "edge", "opera")
BUILDS = re.compile(r"(cargo|rustc|cc1|cc1plus|gcc|g\+\+|clang(\+\+)?(-\d+)?|ld|ld\.lld|lld|mold|ninja|make|cmake|tsc|esbuild|webpack|turbo|vite|gradle|javac|go|compile|link|pytest|makepkg)")
BACKGROUND = re.compile(r"(baloo_file.*|tracker-(extract|miner).*|localsearch.*|updatedb|plocate.*|mandb|man-db|pacman(-key)?|packagekitd|btrfs-scrub.*|snapper.*|kuwai-update.*|fstrim|e2scrub.*)")
NOTED = ("memory", "heat", "program", "agents", "builds", "several", "background", "disk")


def read(path, most=65536):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read(most)
    except OSError:
        return ""


def number(text):
    try:
        return float(text)
    except (TypeError, ValueError):
        return 0.0


def size(n):
    return f"{n / 1e9:.1f}".rstrip("0").rstrip(".") + " GB" if 1e9 <= n < 1e10 else f"{n / 1e9:.0f} GB" if n >= 1e10 else f"{n / 1e6:.0f} MB"


class Machine:
    """What the kernel says about the whole computer."""

    def __init__(self, proc="/proc", sys="/sys", runtime=None, home=None):
        self.proc, self.sys, self.home = Path(proc), Path(sys), home or os.path.expanduser("~")
        self.runtime = Path(runtime or os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")

    def pressure(self, what):
        out = {}
        for line in read(self.proc / "pressure" / what).splitlines():
            m = re.match(r"(some|full) avg10=([\d.]+) avg60=([\d.]+)", line)
            if m:
                out[m[1] + "10"], out[m[1] + "60"] = float(m[2]), float(m[3])
        return out

    def memory(self):
        kib = dict(re.findall(r"^(MemTotal|MemAvailable):\s+(\d+)", read(self.proc / "meminfo"), re.M))
        return {"total": int(kib.get("MemTotal", 0)) * 1024, "free": int(kib.get("MemAvailable", 0)) * 1024}

    def clock(self):
        f = [int(x) for x in read(self.proc / "stat").split("\n", 1)[0].split()[1:9]]
        return (sum(f) - f[3] - f[4], sum(f)) if len(f) == 8 else (0, 0)

    def swapped_in(self):
        m = re.search(r"^pswpin (\d+)", read(self.proc / "vmstat"), re.M)
        return int(m[1]) if m else 0

    def throttled_ms(self):
        return max([number(read(p)) for p in self.sys.glob("devices/system/cpu/cpu*/thermal_throttle/package_throttle_total_time_ms")] or [0])

    def scorching(self):
        for chip in self.sys.glob("class/hwmon/hwmon*"):
            if read(chip / "name").strip() in ("coretemp", "k10temp", "zenpower"):
                now, top = number(read(chip / "temp1_input")), number(read(chip / "temp1_crit"))
                return top > 0 and now >= top - 2000
        return False

    def builds(self):
        """Processor time per compiler, test runner or bundler that is running."""
        out = {}
        for d in os.listdir(self.proc) if self.proc.is_dir() else []:
            if d.isdigit():
                m = re.match(r"\d+ \((.*)\) \S (.*)", read(self.proc / d / "stat", 4096), re.S)
                f = m[2].split() if m else []
                if len(f) > 18 and BUILDS.fullmatch(m[1]):
                    out[d + ":" + f[18]] = int(f[10]) + int(f[11])
        return out

    def power(self):
        kinds = [(read(p / "type").strip(), p) for p in self.sys.glob("class/power_supply/*")]
        laptop = any(k == "Battery" and read(p / "scope").strip() != "Device" for k, p in kinds)
        plugged = any(k in ("Mains", "USB") and read(p / "online").strip() == "1" for k, p in kinds)
        return {"mode": read(self.sys / "firmware/acpi/platform_profile").strip(), "battery": laptop and not plugged}

    def disks(self):
        out, seen = [], set()
        for path in ("/", self.home):
            try:
                st, dev = os.statvfs(path), os.stat(path).st_dev
            except OSError:
                continue
            if dev not in seen and st.f_blocks:
                seen.add(dev)
                out.append({"free": st.f_bavail * st.f_frsize, "total": st.f_blocks * st.f_frsize})
        return out

    def far_screen(self):
        """An outside screen on one graphics card while the desktop draws on the other."""
        session = dict(line.split("=", 1) for line in read(self.runtime / "kuwai-gpu").splitlines() if "=" in line)
        vendor = {"0x10de": "NVIDIA", "0x8086": "Intel", "0x1002": "AMD"}
        draws = {"nvidia": "NVIDIA", "intel": "Intel", "amd": "AMD"}.get(session.get("primary", ""))
        for status in sorted(self.sys.glob("class/drm/card*-*/status")):
            name = status.parent.name.split("-", 1)[1]
            if read(status).strip() != "connected" or read(status.parent / "enabled").strip() != "enabled" or re.match(r"eDP|LVDS|DSI", name):
                continue
            card = vendor.get(read(self.sys / "class/drm" / status.parent.name.split("-", 1)[0] / "device/vendor").strip())
            if draws and card and card != draws:
                return {"card": card, "draws": draws}
        return None


def look(machine, sampler, sleep=time.sleep, clock=time.monotonic):
    """LOOKS readings a moment apart: what changed between each two of them."""
    frames, before = [], None
    for i in range(LOOKS):
        if i:
            sleep(EVERY_S)
        now = {"at": clock(), "clock": machine.clock(), "swap": machine.swapped_in(), "hot": machine.throttled_ms(), "builds": machine.builds()}
        units = sampler.sample()["units"]
        if before:
            span = max(0.001, now["at"] - before["at"])
            busy, whole = (a - b for a, b in zip(now["clock"], before["clock"]))
            alive = [k for k in now["builds"] if k in before["builds"]]
            frames.append({
                "busy": busy / whole if whole > 0 else 0.0,
                "swapIn": max(0, now["swap"] - before["swap"]) / span,
                "throttled": max(0.0, now["hot"] - before["hot"]) / (span * 1000),
                "builds": len(alive), "buildTime": sum(now["builds"][k] - before["builds"][k] for k in alive) / whole if whole > 0 else 0.0,
                "units": [{k: u.get(k) for k in ("key", "id", "label", "main", "mem", "agents", "guard", "section")} | {"cpu": u.get("cpu") or 0.0} for u in units],
            })
        before = now
    return {"frames": frames, "cpus": sampler.cpus, "memory": machine.memory(), "psi": {k: machine.pressure(k) for k in ("cpu", "memory", "io")},
            "scorching": machine.scorching(), "power": machine.power(), "disks": machine.disks(), "screen": machine.far_screen()}


def words(text):
    return " ".join(re.sub(r"[\x00-\x1f\x7f-\x9f\u200e\u200f\u202a-\u202e\u2066-\u2069]", " ", str(text)).split())[:60]


def name_of(u):
    return words(u.get("label") or u.get("main") or "") or "An app"


def leader(frames, field):
    """The row that leads by `field` in every reading, with its average; None when they disagree."""
    tops = [max(f["units"], key=lambda u: u.get(field) or 0, default=None) for f in frames]
    if not tops or any(t is None or t["key"] != tops[0]["key"] or not t.get(field) for t in tops):
        return None, 0.0
    return tops[-1], sum(t[field] for t in tops) / len(tops)


def always(frames, field, least):
    return bool(frames) and all(f[field] >= least for f in frames)


def show(u):
    return {"id": "show", "label": "Show " + name_of(u), "key": u["key"]}


def judge(seen):
    """{kind, say, app?, fix?}: the likeliest cause. The order is how much each one is felt."""
    frames, mem, psi = seen["frames"], seen["memory"], seen["psi"]
    power, everything = seen["power"], {"id": "activity", "label": "Show what is running"}
    stalled = psi["memory"].get("full60", 0) >= 5 and psi["memory"].get("full10", 0) >= 2
    short = mem["total"] and mem["free"] / mem["total"] < 0.12 and always(frames, "swapIn", 200)
    if stalled or short or (mem["total"] and mem["free"] / mem["total"] < 0.05):
        u, held = leader(frames, "mem")
        if not u or held < mem["total"] * 0.15:
            return {"kind": "memory", "say": "Memory is full, and no single app holds most of it. Closing apps you don't need helps most.", "fix": everything}
        most = "most of the memory" if held >= (mem["total"] - mem["free"]) / 2 else "more memory than anything else"
        tip = ("Closing tabs helps most." if any(b in (str(u["id"]) + name_of(u)).lower() for b in BROWSERS) else "Stopping an agent you don't need helps most." if u.get("agents")
               else "Closing other apps helps most." if u.get("guard") == "no" else "Closing it helps most.")
        return {"kind": "memory", "app": name_of(u), "say": f"{name_of(u)} uses {most} ({size(held)}). {tip}", "fix": show(u)}
    if always(frames, "throttled", 0.2) or (seen["scorching"] and always(frames, "busy", 0.3)):
        cooler = power["mode"] == "performance"
        return {"kind": "heat", "say": "The processor is too hot, so it slows itself down. " + ("A calmer power mode and free air vents help." if cooler else "Free its air vents, or give it a harder surface."),
                "fix": {"id": "balanced", "label": "Use Balanced"} if cooler else everything}
    disk = min(seen["disks"], key=lambda d: d["free"] / d["total"], default=None)
    cleanup = {"id": "cleanup", "label": "Open Cleanup"}
    if disk and (disk["free"] < 1.5e9 or disk["free"] / disk["total"] < 0.02):
        return {"kind": "disk-full", "say": f"The disk is full: {size(disk['free'])} left. Making room helps most.", "fix": cleanup}
    if frames and (always(frames, "busy", 0.7) or psi["cpu"].get("some60", 0) >= 30 and always(frames, "busy", 0.5)):
        return busy(frames, seen["cpus"], everything)
    if psi["io"].get("full60", 0) >= 8 and psi["io"].get("full10", 0) >= 5:
        chore = chores(frames)
        if chore:
            return background(chore)
        return {"kind": "disk", "say": "The disk can't keep up with everything that reads and writes to it. It should pass when that is done.", "fix": everything}
    u, share = leader(frames, "cpu")
    if u and all(max(x["cpu"] for x in f["units"]) >= 90 for f in frames) and u.get("section") != "system":
        return {"kind": "program", "app": name_of(u), "say": f"{name_of(u)} is working hard and may feel slow itself. The rest of the computer has room.", "fix": show(u)}
    if power["mode"] in LOW_POWER:
        return {"kind": "mode", "say": ("On battery, the" if power["battery"] else "The") + " power mode saves energy and keeps the processor slow.", "fix": {"id": "balanced", "label": "Use Balanced"}}
    if disk and disk["free"] / disk["total"] < 0.05:
        return {"kind": "disk-full", "say": f"The disk is nearly full: {size(disk['free'])} left. That can slow things down.", "fix": cleanup}
    if seen["screen"]:
        s = seen["screen"]
        return {"kind": "screen", "say": f"A screen is plugged into the {s['card']} graphics while the desktop draws on {s['draws']}, so every picture is copied across.", "fix": {"id": "graphics", "label": "Open graphics settings"}}
    return {"kind": "calm", "say": "Nothing is slowing this computer down right now."}


def chores(frames):
    """Upkeep that worked in every reading: an update, an index, a scrub."""
    def working(f):
        return {u["key"]: u for u in f["units"] if u["cpu"] >= 10 and (BACKGROUND.fullmatch(str(u.get("id") or "")) or BACKGROUND.fullmatch(str(u.get("main") or "")))}
    found = [working(f) for f in frames]
    keys = set.intersection(*map(set, found)) if found else set()
    return [found[-1][k] for k in sorted(keys)]


def background(found):
    update = any(re.match(r"kuwai-update|pacman", str(u.get("id") or "")) for u in found)
    return {"kind": "background", "say": "An update is running in the background. It should pass when that is done." if update
            else "The computer is doing upkeep in the background, like indexing files. It should pass by itself.",
            "fix": {"id": "updates", "label": "Show the update"} if update else {"id": "activity", "label": "Show what is running"}}


def busy(frames, cpus, everything):
    used = [max(0.01, f["busy"] * cpus * 100) for f in frames]
    chore = chores(frames)
    if chore and all(sum(u["cpu"] for u in f["units"] if u["key"] in {c["key"] for c in chore}) >= n * 0.35 for f, n in zip(frames, used)):
        return background(chore)
    if all(f["builds"] >= 3 and f["buildTime"] >= f["busy"] * 0.4 for f in frames):
        return {"kind": "builds", "say": "Several builds or tests run at once and fill the processor. It should pass when they are done.", "fix": everything}
    u, share = leader(frames, "cpu")
    leads = u and all(max(x["cpu"] for x in f["units"]) >= n * 0.45 for f, n in zip(frames, used))
    if leads and (u.get("agents") or 0) >= 3:
        return {"kind": "agents", "app": name_of(u), "say": f"{u['agents']} agents are open in {name_of(u)}, and their work fills the processor. Letting fewer work at once helps most.", "fix": {"id": "agents", "label": "Show agents"}}
    if leads:
        return {"kind": "program", "app": name_of(u), "say": f"{name_of(u)} keeps the processor busy ({min(100, share / cpus):.0f}% of it).", "fix": show(u)}
    if sum(u.get("agents") or 0 for u in frames[-1]["units"]) >= 4:
        return {"kind": "agents", "say": "Many agents are open at once, and together they fill the processor.", "fix": {"id": "agents", "label": "Show agents"}}
    top = {}
    for f in frames:
        for x in sorted(f["units"], key=lambda x: -x["cpu"])[:3]:
            top[name_of(x)] = top.get(name_of(x), 0) + 1
    names = [n for n, c in top.items() if c == len(frames)][:3]
    return {"kind": "several", "say": "Several programs share the processor" + (": " + (", ".join(names[:-1]) + " and " + names[-1] if len(names) > 1 else names[0] + " the most") if names else "") + ".", "fix": everything}


def state():
    return Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "kuwai"


def noted():
    try:
        rows = json.loads(read(state() / "slow.json") or "[]")
    except ValueError:
        rows = []
    return [{"at": int(r["at"]), "kind": r["kind"], "app": words(r.get("app") or "")} for r in (rows if isinstance(rows, list) else [])
            if isinstance(r, dict) and type(r.get("at")) in (int, float) and 0 < r["at"] < 1e11 and r.get("kind") in NOTED][-KEEP:]


def note(kind, app="", now=None):
    """Keeps a slow moment, once per half hour for the same cause."""
    if kind not in NOTED:
        return False
    now = int(now or time.time())
    state().mkdir(mode=0o700, parents=True, exist_ok=True)
    with open(state() / ".slow.lock", "a", encoding="utf-8") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        rows = noted()
        if any(r["kind"] == kind and 0 <= now - r["at"] < AGAIN_S for r in rows):
            return False
        fd, tmp = tempfile.mkstemp(prefix=".slow.", dir=state())
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump((rows + [{"at": now, "kind": kind, "app": words(app)}])[-KEEP:], f)
        os.replace(tmp, state() / "slow.json")
    return True


def in_past(kind, app):
    return {"memory": "Memory ran short" + (f" · {app} held the most" if app else ""), "heat": "The processor was too hot", "agents": "Many agents worked at once",
            "program": f"{app or 'One program'} kept the processor busy", "builds": "Several builds ran at once", "several": "Several programs shared the processor",
            "background": "Updates or upkeep ran in the background", "disk": "The disk couldn’t keep up"}[kind]


def moments(most=4):
    out = [{"at": r["at"], "say": in_past(r["kind"], r["app"])} for r in noted()]
    for folder, say in (("hot", "kuwai itself was busy"), ("freezes", "You noted a frozen window")):
        for d in (state() / folder).glob("[0-9]*-[0-9]*"):
            try:
                out.append({"at": int(time.mktime(time.strptime(d.name, "%Y%m%d-%H%M%S"))), "say": say})
            except ValueError:
                continue
    return sorted(out, key=lambda r: -r["at"])[:most]


def report(machine=None, sampler=None, **more):
    if sampler is None:
        from tasks.rows import Sampler
        sampler = Sampler(mem_every=EVERY_S, detail=False)
    found = judge(look(machine or Machine(), sampler, **more))
    before = moments()
    note(found["kind"], found.get("app", ""))
    return {**found, "moments": before}


def main(argv):
    if argv[:1] == ["--note"] and len(argv) in (2, 3):
        return 0 if argv[1] in NOTED and (note(*argv[1:]) or True) else 2
    if argv not in ([], ["--json"]):
        print("usage: kuwai slow [--json]")
        return 2
    r = report()
    if argv:
        print(json.dumps(r, ensure_ascii=False))
        return 0
    print(r["say"])
    if r["moments"]:
        print("\nSlow moments before")
        for m in r["moments"]:
            print(f"  {time.strftime('%-d %b, %H:%M', time.localtime(m['at']))}  {m['say']}")
    return 0
