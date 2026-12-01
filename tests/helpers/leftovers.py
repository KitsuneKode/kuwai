"""What a test run leaves when it is killed outright, and how the next run finds it.

A folder a run makes is claimed: it holds the run's pid and that process's start time, so a
folder whose process is gone is provably left over (a pid can be reused; a pid with the same
start time can't). gpg-agents are reaped only when their GNUPGHOME is one of these folders, its
run is gone, and the agent is over an hour old: other runs, at the same time, are left alone.
"""
import os
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib"))
from kuwai_leftovers import age_s, claim, owner_alive, start_ticks  # noqa: E402,F401

FAILED = ".kuwai-failed"
STALE_AGENT_S = 3600
LEGACY_S = 6 * 3600


def stop_gnupg(home):
    for what in (["--kill", "all"], ["--remove-socketdir"]):
        try:
            subprocess.run(["gpgconf", "--homedir", str(home), *what], capture_output=True, timeout=10)
        except (OSError, subprocess.TimeoutExpired):
            pass


def stop_gnupg_homes(folder, prefix):
    try:
        homes = [p for p in Path(folder).iterdir() if p.name.startswith(prefix) and p.is_dir()]
    except OSError:
        return
    for home in homes:
        stop_gnupg(home)


def gnupg_home_of(pid):
    try:
        args = Path(f"/proc/{pid}/cmdline").read_bytes().split(b"\0")
    except OSError:
        return None
    for i, a in enumerate(args[:-1]):
        if a == b"--homedir":
            return args[i + 1].decode(errors="replace")
    try:
        env = Path(f"/proc/{pid}/environ").read_bytes().split(b"\0")
    except OSError:
        return None
    for e in env:
        if e.startswith(b"GNUPGHOME="):
            return e[10:].decode(errors="replace")
    return None


def stray_agents(prefix):
    uid = os.getuid()
    found = []
    for p in Path("/proc").iterdir():
        if not p.name.isdigit():
            continue
        try:
            if p.stat().st_uid != uid:
                continue
            name = (p / "comm").read_text().strip()
        except OSError:
            continue
        if name not in ("gpg-agent", "scdaemon", "keyboxd", "dirmngr"):
            continue
        home = gnupg_home_of(int(p.name))
        if not home or not Path(home).name.startswith(prefix):
            continue
        run = Path(home).parent
        if Path(home).exists() and (owner_alive(home) or owner_alive(run)):
            continue
        age = age_s(int(p.name))
        if age is None or age < STALE_AGENT_S:
            continue
        found.append((int(p.name), home))
    return found


def remove_tree(path):
    """Remove a folder a test made even where a fixture left a directory unreadable (a fake /proc/N/fd
    at mode 0): every directory gets u+rwx again on the way down. True when it is gone."""
    path = Path(path)

    def unlock(d):
        try:
            os.chmod(d, 0o700)
            entries = list(os.scandir(d))
        except OSError:
            return
        for entry in entries:
            try:
                if entry.is_dir(follow_symlinks=False):
                    unlock(entry.path)
            except OSError:
                continue

    if path.is_dir() and not path.is_symlink():
        unlock(path)
    shutil.rmtree(path, ignore_errors=True)
    return not path.exists()


def reap(base, run_prefix, gnupg_prefix, failed_keep_s):
    """Remove what earlier runs left in base; returns what was removed, for the tests that check it."""
    now = time.time()
    gone = {"folders": [], "agents": []}
    try:
        entries = list(Path(base).iterdir())
    except OSError:
        entries = []
    for d in entries:
        try:
            if not d.is_dir() or d.is_symlink() or d.stat().st_uid != os.getuid():
                continue
            age = now - d.stat().st_mtime
        except OSError:
            continue
        run = d.name.startswith(run_prefix)
        if not run and not d.name.startswith(gnupg_prefix):
            continue
        alive = owner_alive(d)
        if alive or (alive is None and age < LEGACY_S):
            continue
        if run and (d / FAILED).exists() and age < failed_keep_s:
            continue
        if run:
            stop_gnupg_homes(d, gnupg_prefix)
        else:
            stop_gnupg(d)
        remove_tree(d)
        gone["folders"].append(str(d))
    for pid, home in stray_agents(gnupg_prefix):
        stop_gnupg(home)
        time.sleep(0.2)
        if start_ticks(pid) is not None:
            try:
                os.kill(pid, signal.SIGTERM)
            except OSError:
                pass
        gone["agents"].append(pid)
    return gone


def manager_test_vars(real_env):
    """The PYTEST_* and kuwai-pytest entries in the real user manager's environment, read once,
    read-only, with the addresses the run had before it isolated itself. None when no manager answers."""
    env = {k: real_env[k] for k in ("PATH", "HOME", "XDG_RUNTIME_DIR", "DBUS_SESSION_BUS_ADDRESS") if real_env.get(k)}
    if not env.get("XDG_RUNTIME_DIR"):
        return None
    try:
        r = subprocess.run(["systemctl", "--user", "show-environment"], env=env, stdin=subprocess.DEVNULL,
                           capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        return None
    if r.returncode != 0:
        return None
    return {line for line in r.stdout.splitlines() if line.startswith("PYTEST_") or "kuwai-pytest" in line}
