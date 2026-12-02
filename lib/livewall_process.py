import json
import os
import select
import signal
import socket
import subprocess
import sys
import time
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


def mpv_prop(sock_path, prop, req_id):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as conn:
        conn.settimeout(0.5)
        conn.connect(str(sock_path))
        payload = json.dumps({"command": ["get_property", prop], "request_id": req_id}) + "\n"
        conn.sendall(payload.encode())
        buf = b""
        while True:
            chunk = conn.recv(4096)
            if not chunk:
                break
            buf += chunk
            while b"\n" in buf:
                line, buf = buf.split(b"\n", 1)
                if not line.strip():
                    continue
                try:
                    msg = json.loads(line.decode("utf-8", "replace"))
                except ValueError:
                    continue
                if msg.get("request_id") == req_id:
                    return msg.get("error") == "success", msg.get("data")
    return False, None


def wait_state(pid, fd, sock_path, want_pause, limit_ms):
    deadline = time.monotonic() + (limit_ms / 1000.0)
    poller = select.poll()
    poller.register(fd, select.POLLIN)
    while True:
        if poller.poll(0):
            return False
        if sock_path.is_socket():
            try:
                ok_i, idle = mpv_prop(sock_path, "idle-active", 21)
                ok_p, paused = mpv_prop(sock_path, "pause", 22)
                if ok_i and idle is False and ok_p and paused is want_pause:
                    if want_pause:
                        return True
                    ok_c, core = mpv_prop(sock_path, "core-idle", 23)
                    ok_t, ptime = mpv_prop(sock_path, "playback-time", 24)
                    if ok_c and core is False and ok_t and isinstance(ptime, (int, float)) and ptime >= 0:
                        return True
            except OSError:
                pass
        if time.monotonic() >= deadline:
            return False
        time.sleep(0.08)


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
        elif action == "wait":
            if len(args) < 3:
                return False
            return wait_state(pid, fd, Path(args[0]), args[1] == "true", int(args[2]))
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
