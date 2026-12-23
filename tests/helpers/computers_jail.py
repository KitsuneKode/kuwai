"""Runs inside a bubblewrap jail (tests/session/test_computers_ssh.py): a real sshd on 127.0.0.1:2222, a real
tmux and the real helper, with a home, passwd, network and /tmp of the jail's own. Prints one JSON object."""
import json
import os
import pty
import select
import signal
import subprocess
import sys
import threading
import time
from pathlib import Path

ROOT, HOME, RUN = Path(sys.argv[1]), Path.home(), Path(os.environ["XDG_RUNTIME_DIR"])
TOOL = str(ROOT / "bin/kuwai-computers")
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_computers as computers  # noqa: E402

out = {}


def sh(*argv, **kw):
    return subprocess.run(argv, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=30, **kw)


def until(what, seconds=20):
    end = time.time() + seconds
    while time.time() < end:
        got = what()
        if got:
            return got
        time.sleep(0.1)
    return None


def row():
    return computers.live()["computers"].get("box") or {}


def events(kind):
    return [e for e in computers.live()["events"] if e["kind"] == kind]


def server():
    subprocess.run(["/usr/bin/sshd", "-f", str(HOME / "sshd_config"), "-E", str(HOME / "sshd.log")], check=True)


def drop():
    """Cut every connection and stop the server, as a train tunnel would."""
    for pid in filter(str.isdigit, os.listdir("/proc")):
        try:
            words = Path(f"/proc/{pid}/cmdline").read_bytes()
        except OSError:
            continue
        if words.startswith((b"sshd", b"/usr/bin/sshd")):
            os.kill(int(pid), signal.SIGKILL)


class Terminal:
    def __init__(self, *argv):
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            os.execv(sys.executable, [sys.executable, TOOL, *argv])
        self.seen = b""
        threading.Thread(target=self.read, daemon=True).start()

    def read(self):
        while True:
            try:
                select.select([self.fd], [], [])
                self.seen += os.read(self.fd, 65536)
            except OSError:
                return

    def type(self, text):
        os.write(self.fd, text.encode())


def prepare():
    ssh = HOME / ".ssh"
    ssh.mkdir(mode=0o700)
    for key in (ssh / "id_ed25519", HOME / "hostkey"):
        subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", str(key)], check=True)
    (ssh / "authorized_keys").write_text((ssh / "id_ed25519.pub").read_text())
    (ssh / "known_hosts").write_text("[127.0.0.1]:2222 " + " ".join((HOME / "hostkey.pub").read_text().split()[:2]) + "\n")
    (ssh / "config").write_text("Host box\n  HostName 127.0.0.1\n  Port 2222\nHost stranger\n  HostName localhost\n  Port 2222\n"
                                "Host off\n  HostName 127.0.0.1\n  Port 2223\n")
    (HOME / "sshd_config").write_text(f"Port 2222\nListenAddress 127.0.0.1\nHostKey {HOME}/hostkey\nUsePAM no\nStrictModes no\nPidFile none\n")
    server()


def sending():
    files = HOME / "from here"
    (files / "a folder/inner").mkdir(parents=True)
    odd = "it's $(touch owned) `x`; é \"q\".txt"
    (files / odd).write_text("odd")
    (files / ".hidden").write_text("dot")
    (files / "a folder/inner/deep.txt").write_text("deep")
    (files / "a folder/out").symlink_to("/etc/passwd")
    there = HOME / "Downloads/kuwai"
    args = [str(files / odd), str(files / ".hidden"), str(files / "a folder")]
    first = sh(TOOL, "send", "--json", "box", *args)
    second = sh(TOOL, "send", "--json", "box", *args[:1])
    out["sent"] = json.loads(first.stdout.splitlines()[-1]) if first.stdout else first.stderr
    out["there"] = sorted(str(p.relative_to(there)) for p in there.rglob("*"))
    out["odd"], out["again"] = odd, json.loads(second.stdout.splitlines()[-1])
    out["owned"] = any(p.name == "owned" for p in HOME.rglob("*"))
    out["stranger"] = json.loads(sh(TOOL, "send", "--json", "stranger", args[0]).stdout.splitlines()[-1])
    out["off"] = json.loads(sh(TOOL, "send", "--json", "off", args[0]).stdout.splitlines()[-1])
    out["cut"] = cut(files / odd)
    out["left"] = [p.name for p in there.iterdir() if p.name.startswith(".incoming")]


def cut(path):
    """An archive that ends early must leave nothing behind."""
    import io
    import kuwai_computers_send as sending_lib
    import shlex
    entries, total = sending_lib.gather([str(path)])
    whole = io.BytesIO()
    sending_lib.pack(entries, total, whole, lambda _: None)
    before = len(list((HOME / "Downloads/kuwai").iterdir()))
    argv = computers.through("box", *computers.OURS, *computers.QUIET, remote=("exec sh -c " + shlex.quote(sending_lib.RECEIVE),))
    done = subprocess.run(argv, input=whole.getvalue()[:1024], capture_output=True, timeout=20)
    return [done.returncode != 0, len(list((HOME / "Downloads/kuwai").iterdir())) - before]


def terminal():
    t = Terminal("open", "box")
    out["watching"] = bool(until(lambda: row().get("watch") and row().get("link") == "on"))
    out["lasts"] = row().get("lasts")
    out["pids"] = t.pid in (row().get("pids") or [])
    until(lambda: b"$" in t.seen)
    time.sleep(1.5)
    t.type("sleep 7\r")
    shown = until(lambda: row().get("command"))
    out["running"] = shown
    done = until(lambda: events("done"))
    out["done"] = {k: done[0][k] for k in ("command", "status")} if done else None
    out["seconds"] = done[0]["seconds"] if done else 0
    out["cleared"] = until(lambda: "command" not in row()) is not None
    t.type("python3 -c 'import time; time.sleep(2); print(chr(7), flush=True); time.sleep(12)'\r")
    needs = until(lambda: events("needs"))
    out["needs"] = needs[0]["command"] if needs else None
    drop()
    out["lost"] = until(lambda: row().get("link") == "lost") is not None
    server()
    out["back"] = until(lambda: row().get("link") == "on") is not None
    out["said"] = b"keeps running" in t.seen
    os.kill(t.pid, signal.SIGHUP)
    os.waitpid(t.pid, 0)
    out["closed"] = until(lambda: "window" not in row()) is not None
    out["still_watching"] = "watch" in row()
    last = until(lambda: [e for e in events("done") if e["command"].startswith("python")], 30)
    out["after_close"] = last[0]["command"] if last else None
    out["gone"] = until(lambda: not computers.live()["computers"]) is not None
    out["disconnected"] = until(lambda: not computers.connected("box")) is not None
    out["session_kept"] = sh("tmux", "has-session", "-t", "=kuwai").returncode == 0


prepare()
part = sys.argv[2]
if part == "send":
    out["list"] = {r["name"]: r.get("up") for r in json.loads(sh(TOOL, "list", "--json", "--probe").stdout)}
    sending()
else:
    terminal()
sh("tmux", "kill-server")
print(json.dumps(out))
