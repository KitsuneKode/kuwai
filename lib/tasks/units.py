"""The user manager's units: where their processes are, what they use, and whether systemd starts them again."""
import os
import re
import subprocess

from .names import UNIT
from .table import ME, read

USER_CGROUP = "/sys/fs/cgroup/user.slice/user-%d.slice/user@%d.service" % (ME, ME)
SYSTEM_CGROUP = "/sys/fs/cgroup/system.slice"
SCOPE = re.compile(r"[^/\x00]+\.scope")
SERVICE = re.compile(r"[^/\x00]+\.service")
NAME = re.compile(r"(?!\.)[^/\x00]+\.(scope|service)")


def find(top, depth=0, out=None):
    """{unit: cgroup folder} of every scope and service under a manager's slices."""
    out = {} if out is None else out
    try:
        entries = list(os.scandir(top))
    except OSError:
        return out
    for e in entries:
        if not e.is_dir(follow_symlinks=False):
            continue
        if e.name != "init.scope" and (SCOPE.fullmatch(e.name) or SERVICE.fullmatch(e.name)):
            out.setdefault(e.name, e.path)
        elif e.name.endswith(".slice") and depth < 5:
            find(e.path, depth + 1, out)
    return out


def session_scopes(user_root):
    """The login session's scopes (the compositor and what it started), beside the user manager."""
    top = os.path.dirname(os.path.normpath(user_root))
    try:
        return sorted(e.path for e in os.scandir(top) if e.is_dir(follow_symlinks=False) and re.fullmatch(r"session-[^/]+\.scope", e.name))
    except OSError:
        return []


def pids(path):
    out = []
    for d, _, files in os.walk(path):
        if "cgroup.procs" in files:
            try:
                out.extend(int(x) for x in read(d + "/cgroup.procs").split())
            except (OSError, ValueError):
                pass
    return [p for p in out if p > 0]


def usage(path):
    for line in read(path + "/cpu.stat").splitlines():
        if line.startswith("usage_usec "):
            return int(line.split()[1])
    raise ValueError("no usage")


def memory(path):
    """(held, swap) of a whole cgroup from the kernel's own count, or None: for units whose processes hide their maps."""
    try:
        f = dict(line.split() for line in read(path + "/memory.stat").splitlines() if line.startswith(("anon ", "shmem ")))
        try:
            swap = int(read(path + "/memory.swap.current"))
        except (OSError, ValueError):
            swap = 0
        return int(f["anon"]) + int(f.get("shmem", 0)), swap
    except (OSError, ValueError, KeyError):
        return None


def describe(names, run=subprocess.run, mine=True):
    """{unit: {about, restarts, trigger}} for services of the user's manager, or of the system's."""
    wanted = [n for n in names if NAME.fullmatch(n)]
    if not wanted:
        return {}
    try:
        r = run(["systemctl", *(["--user"] if mine else []), "show", "-p", "Id,Description,Restart,TriggeredBy", "--", *wanted],
                capture_output=True, text=True, timeout=4)
    except (OSError, subprocess.TimeoutExpired):
        return {}
    out = {}
    for block in r.stdout.split("\n\n"):
        f = dict(line.split("=", 1) for line in block.splitlines() if "=" in line)
        if f.get("Id"):
            about = f.get("Description", "")
            out[f["Id"]] = {"about": "" if about.startswith("[systemd-run]") or about == f["Id"] else about,
                            "restarts": f.get("Restart", "no") not in ("no", ""), "trigger": f.get("TriggeredBy", "")}
    return out


def app_like(unit):
    """An app's own unit rather than one of the manager's services."""
    return bool(UNIT.fullmatch(unit)) or bool(SCOPE.fullmatch(unit))
