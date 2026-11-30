import os
import select
import signal
import subprocess
import sys
from pathlib import Path


def identity(proc):
    fields = (proc / "stat").read_bytes().rsplit(b") ", 1)[1].split()
    return fields[0], int(fields[19])


def legacy_owner(proc, record):
    argv = (proc / "cmdline").read_bytes().rstrip(b"\0").split(b"\0")
    if record.name == "livewall-watch.pid":
        return (len(argv) == 3 and os.path.basename(argv[0]) == b"bash"
                and os.path.basename(argv[1]) == b"kuwai-livewall" and argv[2] == b"watch"
                and os.getsid(int(proc.name)) == int(proc.name))
    opts = b"input-ipc-server=" + bytes(record.with_suffix(".sock"))
    return ((proc / "comm").read_bytes().rstrip() == b"mpvpaper"
            and len(argv) >= 4 and argv[-4] == b"-o" and opts in argv[-3].split()
            and b"MPV_HOME=" + bytes(record.parent / "mpvpaper-home")
            in (proc / "environ").read_bytes().split(b"\0"))


def main(action, record, args):
    if action == "spawn":
        with open(os.devnull, "r+b") as quiet:
            child = subprocess.Popen(args, stdin=quiet, stdout=quiet, stderr=quiet, start_new_session=True)
        try:
            _, start = identity(Path("/proc") / str(child.pid))
            record.write_text(f"{child.pid} {start}\n")
        except OSError:
            child.kill()
            child.wait()
            raise
        return True

    fields = record.read_text().split()
    pid = int(fields[0])
    if pid <= 1 or len(fields) not in (1, 2):
        return False
    fd = os.pidfd_open(pid)
    try:
        proc = Path("/proc") / str(pid)
        state, start = identity(proc)
        if state == b"Z" or (len(fields) == 2 and int(fields[1]) != start):
            return False
        if not legacy_owner(proc, record):
            return False
        if action == "pid":
            print(pid)
        elif action == "stop":
            signal.pidfd_send_signal(fd, signal.SIGTERM)
            poller = select.poll()
            poller.register(fd, select.POLLIN)
            if not poller.poll(400):
                signal.pidfd_send_signal(fd, signal.SIGKILL)
                poller.poll(500)
        else:
            return False
        return True
    finally:
        os.close(fd)


if __name__ == "__main__":
    try:
        ok = main(sys.argv[1], Path(sys.argv[2]), sys.argv[3:])
    except (OSError, ValueError, IndexError):
        ok = False
    sys.exit(0 if ok else 1)
