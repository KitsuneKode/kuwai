"""What starts by itself when you log in: the user services you added, what each holds in memory, and a switch for the next login."""
import json
import os
import re
import subprocess
import sys
from pathlib import Path

from tasks import units

TARGETS = ("default.target", "graphical-session.target", "graphical-session-pre.target", "kuwai-shell.service")
UNIT = re.compile(r"[A-Za-z0-9][A-Za-z0-9:_.\\-]*\.service")
OURS = re.compile(r"(kuwai-|pipewire|wireplumber|xdg-|dbus|gnome-keyring|gcr-|gpg-|p11-kit|at-spi|systemd-|org\.freedesktop\.|plasma-polkit)")
INSTALL = re.compile(r"^(WantedBy|RequiredBy|UpheldBy)\s*=\s*\S", re.M)
ONCE = re.compile(r"^Type\s*=\s*oneshot\s*$", re.M)
USAGE = "usage: kuwai startup [--json | off NAME | on NAME]"
TITLES = {"easyeffects": "EasyEffects", "ollama": "Ollama", "voxtype": "Voxtype", "syncthing": "Syncthing", "podman": "Podman", "docker": "Docker", "shuushd": "Shuush"}


def config_home():
    return Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")


def remembered():
    return Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "kuwai" / "startup-off.json"


def turned_off():
    try:
        found = json.loads(remembered().read_text())
    except (OSError, ValueError):
        return []
    return [u for u in found if isinstance(u, str) and UNIT.fullmatch(u) and not OURS.match(u)] if isinstance(found, list) else []


def remember(names):
    path = remembered()
    path.parent.mkdir(parents=True, exist_ok=True)
    part = path.with_suffix(".part")
    part.write_text(json.dumps(sorted(set(names))) + "\n")
    part.replace(path)


def starting(base):
    """The services a login starts, from the links `systemctl --user enable` leaves."""
    found = set()
    for target in TARGETS:
        try:
            found.update(n for n in os.listdir(base / f"{target}.wants") if UNIT.fullmatch(n) and not OURS.match(n))
        except OSError:
            pass
    return found


def unit_text(name, base):
    for folder in (base, Path("/etc/systemd/user"), Path("/usr/lib/systemd/user")):
        try:
            return (folder / name).read_text(errors="replace")
        except OSError:
            continue
    return None


def title(name):
    stem = name.removesuffix(".service")
    return TITLES.get(stem.lower()) or stem.replace("-", " ").replace("_", " ").strip().capitalize()


def about(text):
    found = re.search(r"^Description\s*=\s*(.+)$", text, re.M)
    return found[1].strip()[:160] if found else ""


def items(base=None, cgroup=None):
    base = base or config_home() / "systemd/user"
    on, off = starting(base), set(turned_off())
    running = units.find(cgroup or units.USER_CGROUP)
    rows = []
    for name in on | off:
        text = unit_text(name, base)
        if text is None:
            continue
        held = units.memory(running[name]) if name in running else None
        rows.append({"id": name, "name": title(name), "about": about(text), "on": name in on, "running": name in running,
                     "once": bool(ONCE.search(text)), "bytes": sum(held) if held else 0})
    return sorted(rows, key=lambda r: (-r["bytes"], r["name"].lower()))


def matching(word, rows):
    word = word.lower()
    exact = [r for r in rows if word in (r["id"].lower(), r["id"].lower().removesuffix(".service"), r["name"].lower())]
    return exact or [r for r in rows if word in r["name"].lower()]


def switch(row, on, run=subprocess.run):
    """Changes the next login only: what runs now keeps running. One that systemd couldn't turn back on is left alone."""
    if not INSTALL.search(unit_text(row["id"], config_home() / "systemd/user") or ""):
        return False
    try:
        r = run(["systemctl", "--user", "enable" if on else "disable", "--", row["id"]], capture_output=True, text=True, timeout=15)
    except (OSError, subprocess.TimeoutExpired):
        return False
    if r.returncode:
        return False
    kept = set(turned_off())
    remember(kept - {row["id"]} if on else kept | {row["id"]})
    return True


def size(n):
    return f"{n / 1e9:.1f} GB" if n >= 1e9 else f"{max(1, round(n / 1e6))} MB"


def line(row):
    if row["running"] and row["bytes"]:
        return "uses " + size(row["bytes"]) + " now"
    return "runs once and ends" if row["once"] else "not running now"


def main(argv, run=subprocess.run):
    rows = items()
    if argv in ([], ["--json"]):
        if argv:
            print(json.dumps(rows))
            return 0
        if not rows:
            print("Nothing you added starts when you log in.")
            return 0
        for r in rows:
            print(f"{'on ' if r['on'] else 'off'}  {r['name']:<24} {line(r)}")
        print("\nTurn one off for the next login: kuwai startup off NAME")
        return 0
    if len(argv) != 2 or argv[0] not in ("on", "off"):
        print(USAGE, file=sys.stderr)
        return 2
    on, found = argv[0] == "on", matching(argv[1], rows)
    if len(found) != 1:
        print("More than one matches: " + ", ".join(r["name"] for r in found) if found else f"Nothing called {argv[1]} starts when you log in.", file=sys.stderr)
        return 1
    row = found[0]
    if row["on"] == on:
        print(f"{row['name']} is already {argv[0]}.")
        return 0
    if not switch(row, on, run):
        print(f"{row['name']} couldn't be turned {argv[0]}. Nothing changed.", file=sys.stderr)
        return 1
    print(f"{row['name']} starts at your next login." if on else f"{row['name']} won't start at your next login. It keeps running until then.")
    return 0
