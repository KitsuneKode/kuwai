"""Folders and processes a kuwai helper makes for itself, and what happens to them.

A folder a helper makes is claimed: it holds the helper's pid and that process's start time, so a
folder whose process is gone is provably left over (a pid can be reused; a pid with the same start
time can't). Only claimed folders, or unclaimed ones of the same name over six hours old, are ever
removed, and only by name prefix inside the temporary folder: a folder asked for by name never is.

SIGTERM becomes an exception (terminated), so `with` blocks and `finally` run; a child started
with run() is stopped with SIGTERM too, given ten seconds, then killed.
"""
import json
import os
import shutil
import signal
import subprocess
import time
from pathlib import Path

OWNER = ".kuwai-owner"
VERDICT = "verdict.json"
LEGACY_S = 6 * 3600


class Terminated(BaseException):
    pass


def start_ticks(pid):
    try:
        return int(Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()[19])
    except (OSError, IndexError, ValueError):
        return None


def age_s(pid):
    ticks = start_ticks(pid)
    try:
        up = float(Path("/proc/uptime").read_text().split()[0])
    except (OSError, ValueError):
        return None
    return None if ticks is None else up - ticks / os.sysconf("SC_CLK_TCK")


def claim(folder, pid=None):
    pid = pid or os.getpid()
    Path(folder, OWNER).write_text(f"{pid} {start_ticks(pid)} {pid_space()}\n")
    return Path(folder)


def pid_space():
    """Which set of process numbers this process sees: a sandbox can have its own."""
    try:
        return os.readlink("/proc/self/ns/pid")
    except OSError:
        return "?"


def owner_alive(folder):
    """True or False for a claimed folder, None for one nobody claimed or whose owner can't be seen from here."""
    try:
        said = Path(folder, OWNER).read_text().split()
        pid, ticks = int(said[0]), int(said[1])
    except (OSError, ValueError, IndexError):
        return None
    if len(said) > 2 and said[2] != pid_space():
        return None
    return start_ticks(pid) == ticks


def _raise_terminated(signum, frame):
    signal.signal(signal.SIGTERM, signal.SIG_DFL)
    raise Terminated()


def exit_cleanly_on_term():
    signal.signal(signal.SIGTERM, _raise_terminated)


LIVE = set()


def stop_running():
    for p in list(LIVE):
        p.terminate()


def run(cmd, **kw):
    """subprocess.run(capture_output=True, text=True), but an interrupted run stops its child gently."""
    kw.pop("capture_output", None)
    kw.setdefault("stdout", subprocess.PIPE)
    kw.setdefault("stderr", subprocess.PIPE)
    kw.setdefault("text", True)
    timeout = kw.pop("timeout", None)
    with subprocess.Popen(cmd, **kw) as p:
        LIVE.add(p)
        try:
            out, err = p.communicate(timeout=timeout)
        except BaseException:
            p.terminate()
            try:
                p.communicate(timeout=10)
            except BaseException:
                p.kill()
            raise
        finally:
            LIVE.discard(p)
        return subprocess.CompletedProcess(p.args, p.returncode, out, err)


def _mine(d):
    try:
        return d.is_dir() and not d.is_symlink() and d.stat().st_uid == os.getuid()
    except OSError:
        return False


def _age(d, now):
    try:
        return now - d.stat().st_mtime
    except OSError:
        return 0


def reap_dead(base, prefix, legacy_s=LEGACY_S):
    """Remove prefix* folders in base whose claimant is gone (unclaimed: over legacy_s old)."""
    now, gone = time.time(), []
    try:
        entries = sorted(Path(base).iterdir())
    except OSError:
        return gone
    for d in entries:
        if not d.name.startswith(prefix) or not _mine(d):
            continue
        alive = owner_alive(d)
        if alive or (alive is None and _age(d, now) < legacy_s):
            continue
        shutil.rmtree(d, ignore_errors=True)
        gone.append(str(d))
    return gone


def write_verdict(folder, passed):
    Path(folder, VERDICT).write_text(json.dumps({"passed": bool(passed), "at": time.time()}) + "\n")


def verdict(folder):
    try:
        return bool(json.loads(Path(folder, VERDICT).read_text())["passed"])
    except (OSError, ValueError, KeyError, TypeError):
        return None


def keep_runs(base, prefix, passed_keep=3, failed_days=14, legacy_s=LEGACY_S):
    """Of the claimed prefix* run folders in base: every failed one (failed_days), the newest
    passed_keep passed ones, nothing interrupted past legacy_s. A folder in use is kept."""
    now, gone, passed = time.time(), [], []
    try:
        entries = [d for d in Path(base).iterdir() if d.name.startswith(prefix) and _mine(d)]
    except OSError:
        return gone
    for d in entries:
        alive = owner_alive(d)
        if alive is None or alive:
            continue
        v, age = verdict(d), _age(d, now)
        if v is True:
            try:
                passed.append((d.stat().st_mtime, d))
            except OSError:
                continue
        elif (v is False and age > failed_days * 86400) or (v is None and age > legacy_s):
            shutil.rmtree(d, ignore_errors=True)
            gone.append(str(d))
    for _, d in sorted(passed, reverse=True)[passed_keep:]:
        shutil.rmtree(d, ignore_errors=True)
        gone.append(str(d))
    return gone
