"""Tie an explicit idle hold to a local process without recording its arguments."""

import os
from pathlib import Path
import select
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
MAX_SECONDS = 2 * 60 * 60


def identity(pid):
    proc = Path("/proc") / str(pid)
    if pid <= 1 or proc.stat().st_uid != os.getuid():
        raise ValueError("not a local job")
    fields = (proc / "stat").read_text().rsplit(")", 1)[1].split()
    if fields[0] in ("Z", "X"):
        raise ValueError("job ended")
    return fields[19]


def watch(pid, start):
    fd = os.pidfd_open(pid)
    try:
        if identity(pid) != start:
            return 1
        poll = select.poll()
        poll.register(fd, select.POLLIN)
        if poll.poll(0):
            return 1
        print("alive", flush=True)
        poll.poll(MAX_SECONDS * 1000)
        return 0
    finally:
        os.close(fd)


def track(kind, pid=None):
    if not os.environ.get("WAYLAND_DISPLAY") or not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return False
    if os.environ.get("XDG_RUNTIME_DIR") != f"/run/user/{os.getuid()}":
        return False
    pid = pid or os.getpid()
    try:
        start = identity(pid)
        stable = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share") / "kuwai"
        root = Path(os.environ.get("KUWAI_ROOT") or stable)
        cmd = ["qs", "ipc", "-p", str(root / "shell"), "call", "caffeine", "track", kind, str(pid), start]
        result = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, timeout=2)
        return result.returncode == 0 and result.stdout.strip() == b"true"
    except (OSError, ValueError, IndexError, subprocess.TimeoutExpired):
        return False


def main(args):
    if len(args) == 3 and args[0] == "watch":
        return watch(int(args[1]), args[2])
    if len(args) == 3 and args[0] == "track":
        return 0 if track(args[1], int(args[2])) else 1
    if len(args) >= 3 and args[:2] == ["run", "--"]:
        if not track("command"):
            print("Could not start a temporary idle hold. Check the unlocked Kuwai session and current Caffeine mode.", file=sys.stderr)
            return 1
        os.execvp(args[2], args[2:])
    print("usage: kuwai caffeine run -- COMMAND [ARGS…]", file=sys.stderr)
    return 2


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except (ValueError, IndexError, OSError) as error:
        if sys.argv[1:2] == ["run"]:
            print(f"Could not run the command: {error}", file=sys.stderr)
        sys.exit(1)
