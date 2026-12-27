"""Keep heavy work away from the desktop: its own low-priority slice, and a wait while memory is short.

Every heavy job runs in a scope of app-batch-work.slice, inside the app-batch.slice that `kuwai batch`
uses. A CPU weight counts between siblings only, so the low weight belongs on app-batch.slice, where the
work meets the browser and the terminal. The memory ceiling is on the work slice, so several jobs at once
share it. Both are set at runtime, which needs no root and no installed file.
"""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

BATCH = "app-batch.slice"
SLICE = "app-batch-work.slice"
BATCH_WEIGHT = "20"
SLICE_LIMITS = ("MemoryHigh=25%", "MemorySwapMax=3G")
WAIT_AT = 10.0
GO_AT = 4.0
WAIT_MAX_S = 900
LOOK_EVERY_S = 5
BUSY = 75


def cgroup():
    try:
        return Path("/proc/self/cgroup").read_text()
    except OSError:
        return ""


def heavy_group(text):
    return any(part.startswith("app-batch") and part.endswith(".slice") for part in text.strip().split("/"))


def scope_args(runner, argv):
    return [runner, "--user", "--scope", "--quiet", "--collect", f"--slice={SLICE}",
            "--property=CPUWeight=20", "--property=IOWeight=20",
            "--property=MemoryHigh=10%", "--property=MemoryMax=20%",
            "--property=MemorySwapMax=1G", "--", *argv]


def test_budget(jobs):
    group = Path("/sys/fs/cgroup") / cgroup().strip().partition("::")[2].lstrip("/")
    try:
        if int((group / "memory.high").read_text()) <= 4 << 30 and int((group / "memory.max").read_text()) <= 6 << 30:
            return max(1, min(jobs, 4, (os.cpu_count() or 2) // 2))
    except (OSError, ValueError):
        pass
    runner = manager_runner()
    if not runner or os.environ.get("KUWAI_TEST_SCOPE"):
        sys.exit("Parallel tests require a memory-limited scope")
    wait_for_calm()
    os.environ["KUWAI_TEST_SCOPE"] = "1"
    args = scope_args(runner, [sys.executable, *sys.argv])
    total = os.sysconf("SC_PAGE_SIZE") * os.sysconf("SC_PHYS_PAGES")
    args[args.index("--property=MemoryHigh=10%")] = f"--property=MemoryHigh={min(4 << 30, total // 10)}"
    args[args.index("--property=MemoryMax=20%")] = f"--property=MemoryMax={min(6 << 30, total // 5)}"
    os.execv(runner, args)


def stalled(proc=None):
    """Share of the last ten seconds in which every program waited for memory, or None when unknown."""
    path = Path(proc or os.environ.get("KUWAI_PROC", "/proc")) / "pressure/memory"
    try:
        lines = path.read_text().splitlines()
    except OSError:
        return None
    for line in lines:
        kind, _, rest = line.partition(" ")
        if kind != "full":
            continue
        for field in rest.split():
            name, _, value = field.partition("=")
            if name == "avg10":
                try:
                    return float(value)
                except ValueError:
                    return None
    return None


def wait_for_calm(wait=True, read=None, sleep=time.sleep, clock=time.monotonic, say=None):
    """Hold heavy work back while memory is short. False when it is short and wait is off."""
    read = read or stalled
    say = say or (lambda line: print(line, file=sys.stderr, flush=True))
    now = read()
    if now is None or now < WAIT_AT:
        return True
    if not wait:
        return False
    say("Memory is short: waiting for it to ease before starting (Ctrl+C to stop)")
    until = clock() + WAIT_MAX_S
    while clock() < until:
        sleep(LOOK_EVERY_S)
        now = read()
        if now is None or now < GO_AT:
            return True
    say("Memory is still short: starting anyway, at low priority")
    return True


def settle_slices(run=subprocess.run):
    """The slices' own limits, until the next login. A CPU weight someone set stays."""
    def ctl(*args):
        return run(["systemctl", "--user", *args], capture_output=True, text=True, timeout=5)
    try:
        weight = ctl("show", "--property=CPUWeight", "--value", BATCH).stdout.strip()
        if weight in ("", "[not set]", "100"):
            ctl("set-property", "--runtime", BATCH, f"CPUWeight={BATCH_WEIGHT}")
        ctl("set-property", "--runtime", SLICE, *SLICE_LIMITS)
    except (OSError, subprocess.SubprocessError):
        pass


def manager_runner():
    runner = shutil.which("systemd-run")
    if not runner or not os.environ.get("DBUS_SESSION_BUS_ADDRESS", "").startswith("unix:path=/run/user/"):
        return None
    try:
        ready = subprocess.run(["systemctl", "--user", "show", "--property=Version"], capture_output=True, timeout=2)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return runner if ready.returncode == 0 else None


def launch(argv, *, automatic=False, wait=True):
    if not argv:
        return 2
    if automatic and heavy_group(cgroup()):
        return None
    runner = manager_runner()
    if runner:
        if not wait_for_calm(wait):
            print("Memory is short right now: run it again in a minute", file=sys.stderr)
            return BUSY
        settle_slices()
        os.environ.setdefault("KUWAI_GATE_JOBS", "2")
        try:
            os.execv(runner, scope_args(runner, argv))
        except OSError:
            pass
    if not automatic:
        print("A user systemd session is required to isolate the job.", file=sys.stderr)
        return 1
    return None


def isolate_check(wait=True):
    if os.environ.get("KUWAI_SANDBOX_SESSION") or os.environ.get("KUWAI_TESTING"):
        return
    if launch([sys.executable, *sys.argv], automatic=True, wait=wait) == BUSY:
        sys.exit(BUSY)


if __name__ == "__main__":
    sys.exit(launch(sys.argv[1:]))
