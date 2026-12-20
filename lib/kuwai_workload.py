"""Keep memory-intensive checks out of the provider process group."""
import os
from pathlib import Path
import shutil
import subprocess
import sys


def agent_group(cgroup):
    return any(part.startswith("t3code-") and part.endswith(".scope")
               for part in cgroup.strip().split("/"))


def scope_args(runner, argv):
    return [runner, "--user", "--scope", "--quiet", "--collect", "--slice=app-kuwai-work.slice",
            "--property=CPUWeight=20", "--property=IOWeight=20",
            "--property=MemoryHigh=10%", "--property=MemoryMax=20%",
            "--property=MemorySwapMax=1G", "--", *argv]


def launch(argv, *, automatic=False):
    if not argv:
        return 2
    if automatic:
        try:
            if not agent_group(Path("/proc/self/cgroup").read_text()):
                return
        except OSError:
            return
    runner = shutil.which("systemd-run")
    if runner and os.environ.get("DBUS_SESSION_BUS_ADDRESS", "").startswith("unix:path=/run/user/"):
        try:
            ready = subprocess.run(["systemctl", "--user", "show", "--property=Version"],
                                   capture_output=True, timeout=2)
            if ready.returncode == 0:
                os.environ.setdefault("KUWAI_GATE_JOBS", "2")
                os.execv(runner, scope_args(runner, argv))
        except (OSError, subprocess.TimeoutExpired):
            pass
    if not automatic:
        print("A user systemd session is required to isolate the job.", file=sys.stderr)
        return 1


def isolate_check():
    if os.environ.get("KUWAI_SANDBOX_SESSION") or os.environ.get("KUWAI_TESTING"):
        return
    launch([sys.executable, *sys.argv], automatic=True)


if __name__ == "__main__":
    sys.exit(launch(sys.argv[1:]))
