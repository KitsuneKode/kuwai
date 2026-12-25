import os
import signal
import time
from pathlib import Path

STARTING_WAIT = 0.6
STARTING_STEP = 0.05


def pids_named(name, proc=Path("/proc")):
    found = []
    uid = os.getuid()
    try:
        entries = list(proc.iterdir())
    except OSError:
        return found
    for entry in entries:
        if not entry.name.isdigit():
            continue
        try:
            if entry.stat().st_uid != uid:
                continue
            comm = (entry / "comm").read_text(encoding="utf-8", errors="replace").strip()
        except OSError:
            continue
        if comm == name:
            found.append(int(entry.name))
    return found


def survives(pid, sig, proc=Path("/proc")):
    try:
        status = (proc / str(pid) / "status").read_text(encoding="utf-8", errors="replace")
    except OSError:
        return False
    bit = 1 << (int(sig) - 1)
    for line in status.splitlines():
        field, _, value = line.partition(":")
        if field in ("SigBlk", "SigIgn", "SigCgt") and int(value.strip() or "0", 16) & bit:
            return True
    return False


def send(pids, sig, wait=STARTING_WAIT):
    if os.environ.get("KUWAI_APP_RELOAD") == "0":
        return 0
    waiting = list(pids)
    sent = 0
    deadline = time.monotonic() + wait
    while waiting:
        still = []
        for pid in waiting:
            if not survives(pid, sig):
                if Path(f"/proc/{pid}").exists():
                    still.append(pid)
                continue
            try:
                os.kill(pid, sig)
                sent += 1
            except OSError:
                pass
        waiting = still
        if waiting:
            if time.monotonic() >= deadline:
                break
            time.sleep(STARTING_STEP)
    return sent


def reload_kitty():
    return send(pids_named("kitty"), signal.SIGUSR1)
