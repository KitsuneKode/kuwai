"""One rehearsal on the machine at a time: the slots every kuwai-rehearse takes before it stages.

Two pools: `full` (every scene, the gate) and `targeted` (prefix filters, --changed, the pill), one
slot each unless the owner raises it (KUWAI_REHEARSE_FULL_SLOTS / KUWAI_REHEARSE_TARGETED_SLOTS, or
lines `full = 2` / `targeted = 2` in ~/.config/kuwai/rehearse-slots). A holder is a file in the lock
folder ($XDG_RUNTIME_DIR/kuwai/rehearse-slots, ~/.cache/kw/rehearse-slots without one) naming its
pid, that pid's start time and its output folder; a holder whose pid is gone or was reused is
reclaimed. The folder's own flock guards every look and change, so two runs never take one slot.
"""
import fcntl
import json
import os
import shutil
import subprocess
import sys
import time
from contextlib import contextmanager
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import kuwai_leftovers as leftovers  # noqa: E402

POOLS = ("full", "targeted")
DEFAULT_SLOTS = 1
NICE = 10
NO_SLOT = 75


class Busy(Exception):
    def __init__(self, pool, holders):
        super().__init__(pool)
        self.pool = pool
        self.holders = holders


def folder(env=None):
    env = os.environ if env is None else env
    runtime = env.get("XDG_RUNTIME_DIR")
    if runtime:
        return Path(runtime) / "kuwai" / "rehearse-slots"
    return Path(env.get("HOME") or Path.home()) / ".cache" / "kw" / "rehearse-slots"


def limit(pool, env=None):
    env = os.environ if env is None else env
    raw = env.get(f"KUWAI_REHEARSE_{pool.upper()}_SLOTS")
    if raw is None:
        config = Path(env.get("XDG_CONFIG_HOME") or Path(env.get("HOME") or Path.home()) / ".config") / "kuwai" / "rehearse-slots"
        try:
            lines = config.read_text().splitlines()
        except OSError:
            lines = []
        for line in lines:
            key, _, value = line.partition("=")
            if key.strip() == pool:
                raw = value.strip()
    try:
        return max(1, int(raw))
    except (TypeError, ValueError):
        return DEFAULT_SLOTS


def _alive(info):
    try:
        return leftovers.start_ticks(int(info["pid"])) == info["ticks"]
    except (KeyError, TypeError, ValueError):
        return False


def holders(where, pool=None):
    """The live holders (pool, pid, out), oldest first; dead ones are removed on the way."""
    found = []
    for path in sorted(Path(where).glob("*.json")):
        try:
            info = json.loads(path.read_text())
        except (OSError, ValueError):
            info = {}
        if not _alive(info):
            path.unlink(missing_ok=True)
            continue
        if pool is None or info.get("pool") == pool:
            found.append(info)
    return sorted(found, key=lambda i: i.get("since", 0))


@contextmanager
def _guard(where):
    where.mkdir(parents=True, exist_ok=True, mode=0o700)
    with open(where / ".lock", "a+") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(lock, fcntl.LOCK_UN)


def try_take(pool, out, where=None, env=None, pid=None):
    """This run's slot file, or Busy with who holds the pool (or writes to the same folder)."""
    where = Path(where or folder(env))
    pid = pid or os.getpid()
    with _guard(where):
        live = holders(where)
        same = [h for h in live if h.get("out") and out and Path(h["out"]) == Path(out)]
        mine = [h for h in live if h.get("pool") == pool]
        if same:
            raise Busy(pool, same)
        if len(mine) >= limit(pool, env):
            raise Busy(pool, mine)
        info = {"pool": pool, "pid": pid, "ticks": leftovers.start_ticks(pid), "out": str(out or ""), "since": time.time()}
        path = where / f"{pool}-{pid}.json"
        part = where / f".{pool}-{pid}.part"
        part.write_text(json.dumps(info) + "\n")
        os.replace(part, path)
        return path


def describe(busy):
    outs = ", ".join(h.get("out") or f"pid {h.get('pid')}" for h in busy.holders)
    return f"{len(busy.holders)} running: {outs}"


def take(pool, out, wait=True, where=None, env=None, poll=2.0, say=None, sleep=time.sleep):
    say = say or (lambda line: print(line, file=sys.stderr, flush=True))
    told = None
    while True:
        try:
            return try_take(pool, out, where, env)
        except Busy as busy:
            if not wait:
                raise
            now = describe(busy)
            if now != told:
                say(f"waiting for a rehearsal slot ({now})")
                told = now
            sleep(poll)


def give_back(path):
    if path is None:
        return
    path = Path(path)
    with _guard(path.parent):
        try:
            if json.loads(path.read_text()).get("pid") == os.getpid():
                path.unlink()
        except (OSError, ValueError):
            pass


@contextmanager
def held(pool, out, wait=True, where=None, env=None, poll=2.0, say=None):
    path = take(pool, out, wait=wait, where=where, env=env, poll=poll, say=say)
    try:
        yield path
    finally:
        give_back(path)


def lower_priority(run=subprocess.run, nice=os.nice, pid=None):
    """Nice 10 and the idle I/O class for this run and every stage it starts (they inherit both)."""
    now = nice(0)
    if now < NICE:
        nice(NICE - now)
    if shutil.which("ionice"):
        run(["ionice", "-c", "3", "-p", str(pid or os.getpid())], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
