"""Detect running desktop apps still holding deleted system binaries or libraries after an update."""
import os
import re
import shlex
import signal
import time
from pathlib import Path

PROTECTED_BINS = frozenset({
    "hyprland", "quickshell", "qs", "systemd", "dbus-daemon", "dbus-broker",
    "pipewire", "pipewire-pulse", "wireplumber", "polkitd", "xdg-desktop-portal",
    "xdg-desktop-portal-hyprland", "xdg-desktop-portal-gtk", "xwayland",
    "gnome-keyring-daemon", "gcr-ssh-agent", "ssh-agent", "gpg-agent",
    "voxtype", "kuwai", "kuwai-update", "kuwai-shell", "kuwai-auth-ctl",
    "bash", "zsh", "sh", "dash", "fish", "python", "python3", "node", "bun",
    "sudo", "pkexec", "su", "login", "agetty", "greetd",
})

SYSTEM_PREFIXES = ("/usr/", "/opt/", "/lib/", "/lib64/")
SKIP_MAP_SUBSTR = ("/memfd:", "/tmp/", "/dev/shm/", "/var/tmp/", "/.cache/", "/.local/", "fontconfig", "/SYSV")
MAP_DELETED_RE = re.compile(r"\s(/\S+(?:\s+\S+)*)\s+\(deleted\)\s*$")


def default_app_dirs():
    home = Path.home()
    return [
        Path("/usr/share/applications"),
        home / ".local/share/applications",
        Path("/var/lib/flatpak/exports/share/applications"),
        home / ".local/share/flatpak/exports/share/applications",
    ]


def parse_desktop_entry(path):
    entry, in_main = {}, False
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            for raw in fh:
                line = raw.strip()
                if not line or line.startswith("#"):
                    continue
                if line.startswith("["):
                    if in_main:
                        break
                    in_main = line == "[Desktop Entry]"
                elif in_main and "=" in line:
                    k, v = line.split("=", 1)
                    entry[k.strip()] = v.strip()
    except OSError:
        return None
    if entry.get("Type", "Application") != "Application":
        return None
    if "true" in (entry.get("NoDisplay", "").lower(), entry.get("Hidden", "").lower()):
        return None
    name = entry.get("Name", "").strip()
    exec_line = entry.get("Exec", "").strip()
    if not name or not exec_line:
        return None
    try:
        tokens = shlex.split(exec_line)
    except ValueError:
        tokens = exec_line.split()
    binary = ""
    for tok in tokens:
        if tok == "env" or "=" in tok:
            continue
        binary = os.path.basename(tok).lower()
        break
    if not binary or binary in PROTECTED_BINS:
        return None
    app_id = Path(path).stem
    wm = entry.get("StartupWMClass", "").strip().lower()
    return {"appId": app_id, "name": name, "binary": binary, "wm": wm}


def desktop_index(app_dirs=None):
    by_key = {}
    for directory in (app_dirs if app_dirs is not None else default_app_dirs()):
        d = Path(directory)
        if not d.is_dir():
            continue
        try:
            files = sorted(d.glob("*.desktop"))
        except OSError:
            continue
        for f in files:
            info = parse_desktop_entry(f)
            if not info:
                continue
            keys = {info["binary"], info["appId"].lower()}
            if info["wm"]:
                keys.add(info["wm"])
            if "." in info["appId"]:
                keys.add(info["appId"].rsplit(".", 1)[-1].lower())
            for k in keys:
                if k and k not in PROTECTED_BINS:
                    by_key.setdefault(k, info)
    return by_key


def normalize_exe(exe_path):
    clean = re.sub(r"\s+\(deleted\)$", "", exe_path or "").strip()
    base = os.path.basename(clean).lower()
    for suffix in ("-bin", "-esr", ".bin"):
        if base.endswith(suffix) and len(base) > len(suffix):
            return base, base[:-len(suffix)]
    return base, ""


def uses_deleted_system_file(pid_dir):
    try:
        exe = os.readlink(pid_dir / "exe")
    except OSError:
        exe = ""
    if exe.endswith(" (deleted)") and exe.startswith(SYSTEM_PREFIXES):
        return True, exe
    try:
        with open(pid_dir / "maps", encoding="utf-8", errors="replace") as fh:
            for line in fh:
                if "(deleted)" not in line:
                    continue
                m = MAP_DELETED_RE.search(line)
                if not m:
                    continue
                mapped = m.group(1)
                if mapped.startswith(SYSTEM_PREFIXES) and not any(s in mapped for s in SKIP_MAP_SUBSTR):
                    return True, exe
    except OSError:
        pass
    return False, exe


def stale_running_apps(proc_root="/proc", app_dirs=None, uid=None, skip_pids=None):
    my_uid = os.getuid() if uid is None else uid
    skip = set(skip_pids or ()) | {os.getpid()}
    index = desktop_index(app_dirs)
    if not index:
        return []
    proc = Path(proc_root)
    if not proc.is_dir():
        return []
    found = {}
    try:
        entries = list(os.scandir(proc))
    except OSError:
        return []
    for entry in entries:
        if not entry.name.isdigit():
            continue
        pid = int(entry.name)
        if pid in skip:
            continue
        pid_dir = proc / entry.name
        try:
            st = os.stat(pid_dir)
        except OSError:
            continue
        if st.st_uid != my_uid:
            continue
        stale, exe = uses_deleted_system_file(pid_dir)
        if not stale:
            continue
        exe_base, exe_alt = normalize_exe(exe)
        try:
            comm = (pid_dir / "comm").read_text(encoding="utf-8", errors="replace").strip().lower()
        except OSError:
            comm = ""
        if exe_base in PROTECTED_BINS or comm in PROTECTED_BINS:
            continue
        app = None
        for key in (exe_base, exe_alt, comm):
            if key and key in index:
                app = index[key]
                break
        if not app:
            continue
        bucket = found.setdefault(app["appId"], {"name": app["name"], "appId": app["appId"], "pids": []})
        bucket["pids"].append(pid)
    out = sorted(found.values(), key=lambda x: x["name"].lower())
    for item in out:
        item["pids"].sort()
    return out[:12]


def stop_user_pids(pids, proc_root="/proc", uid=None, kill_fn=os.kill, wait_s=2.0):
    my_uid = os.getuid() if uid is None else uid
    proc = Path(proc_root)
    targets = []
    for raw in pids:
        try:
            pid = int(raw)
        except (TypeError, ValueError):
            continue
        if pid <= 1 or pid == os.getpid():
            continue
        pid_dir = proc / str(pid)
        try:
            st = os.stat(pid_dir)
            comm = (pid_dir / "comm").read_text(encoding="utf-8", errors="replace").strip().lower()
        except OSError:
            continue
        if st.st_uid != my_uid or comm in PROTECTED_BINS:
            continue
        targets.append(pid)
    signalled = []
    for pid in sorted(set(targets)):
        try:
            kill_fn(pid, signal.SIGTERM)
            signalled.append(pid)
        except OSError:
            pass
    deadline = time.monotonic() + max(0.0, wait_s)
    while signalled and time.monotonic() < deadline:
        alive = []
        for pid in signalled:
            if (proc / str(pid)).exists():
                alive.append(pid)
        if not alive:
            break
        time.sleep(0.08)
    return signalled
