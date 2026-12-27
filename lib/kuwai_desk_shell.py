"""kuwai desktop exec: a command from the agent's own shell, run on the desktop that agent has.

The agent's MCP server listens on a socket beside the desktop. A shell finds it by family: the agent is an ancestor of
both. So no key is handed to a model, nothing is written to an agent's settings, and what is asked through a shell needs
the same permission as a tool call. The command ends when the shell that asked goes.
"""
import contextlib
import json
import os
import socket
import struct
import sys
import threading
import time
from pathlib import Path

import kuwai_leftovers as leftovers

SOCKET = "shell.sock"
WRAPPERS = {"sh", "bash", "zsh", "dash", "fish", "env", "kuwai", "nice", "setpriv", "timeout"}
MANAGERS = {"systemd", "init"}
CHUNK = 64 * 1024
TURN_S = 1.0
NO_DESKTOP = "No desktop of yours is open. Call desktop_start first, then run this again."
NOT_REACHED = "This shell isn't allowed to reach your desktop. Use the desktop_run tool instead."


def parent(pid):
    try:
        return int(Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()[1])
    except (OSError, ValueError, IndexError):
        return 0


def called(pid):
    try:
        return Path(f"/proc/{pid}/comm").read_text().strip()
    except OSError:
        return ""


def ancestors(pid):
    found = []
    while (pid := parent(pid)) > 1 and len(found) < 64:
        found.append(pid)
    return found


def agent_of(server):
    """The program that started this MCP server: its nearest ancestor that isn't a shell or a session manager."""
    for pid in ancestors(server):
        name = called(pid)
        if name in MANAGERS:
            return None
        if name not in WRAPPERS:
            return pid
    return None


class Link:
    """The agent's end: takes commands from that agent's shells for one desktop, for as long as the server runs."""

    def __init__(self, meta, open_desk, agent=None):
        self.path = Path(meta) / SOCKET
        self.open_desk = open_desk
        self.agent = agent or agent_of(os.getpid())
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.path.unlink(missing_ok=True)
        self.sock.bind(str(self.path))
        os.chmod(self.path, 0o600)
        self.sock.listen(8)
        threading.Thread(target=self._listen, daemon=True).start()

    def close(self):
        try:
            self.sock.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass
        self.sock.close()
        self.path.unlink(missing_ok=True)

    def _listen(self):
        while True:
            try:
                conn, _ = self.sock.accept()
            except OSError:
                return
            threading.Thread(target=self._serve, args=(conn,), daemon=True).start()

    def known(self, conn):
        pid, uid, _ = struct.unpack("3i", conn.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12))
        return uid == os.getuid() and pid > 0 and self.agent in ancestors(pid)

    def _serve(self, conn):
        from kuwai_act import ActError
        from kuwai_desktop import DesktopError

        def say(**doc):
            conn.sendall((json.dumps(doc) + "\n").encode())
        with conn:
            try:
                conn.settimeout(5)
                if not self.known(conn):
                    say(error=NO_DESKTOP)
                    conn.shutdown(socket.SHUT_WR)
                    conn.recv(1 << 16)
                    return
                with conn.makefile("r", encoding="utf-8") as lines:
                    asked = json.loads(lines.readline(1 << 20))
                self._run(conn, say, asked)
            except (DesktopError, ActError) as exc:
                said = exc.result()["error"]
                with contextlib.suppress(OSError):
                    say(error=said.get("message") or said.get("say") or "That was refused.")
            except (OSError, ValueError, KeyError, TypeError):
                return

    def _run(self, conn, say, asked):
        from kuwai_act import ActError
        from kuwai_desktop import DesktopError
        desk, job, code = self.open_desk(), None, None
        argv, cwd = asked["argv"], asked.get("cwd")
        if not isinstance(argv, list) or not argv or not all(isinstance(a, str) and "\0" not in a for a in argv) or not isinstance(cwd, (str, type(None))):
            raise DesktopError("bad_command", "Name the program to run.")
        conn.setblocking(False)
        try:
            while code is None:
                try:
                    got = desk.follow(job, TURN_S, CHUNK) if job else desk.follow(None, .1, CHUNK, argv, cwd)
                except DesktopError as exc:
                    if exc.code != "person_has_it" or job is None:
                        raise
                    time.sleep(TURN_S)
                    got = {}
                job, code = got.get("job", job), got.get("exit")
                conn.setblocking(True)
                if got.get("said_untrusted"):
                    say(out=got["said_untrusted"])
                conn.setblocking(False)
                if self._left(conn):
                    return
            conn.setblocking(True)
            say(exit=code)
        finally:
            conn.setblocking(False)
            if job and code is None and self._left(conn):
                with contextlib.suppress(DesktopError, ActError):
                    desk.follow(job, 0, CHUNK, stop=True)

    @staticmethod
    def _left(conn):
        try:
            return conn.recv(1) == b""
        except BlockingIOError:
            return False
        except OSError:
            return True


def find(desktops, pid=None):
    """Of the open desktops, the one whose agent is the closest ancestor of this process."""
    family = ancestors(pid or os.getpid())
    near = []
    for sid, meta, state in desktops:
        owner = state["owner"]
        agent = agent_of(owner["pid"]) if leftovers.start_ticks(owner.get("pid") or 0) == owner.get("start") else None
        if agent in family and (Path(meta) / SOCKET).exists():
            near.append((family.index(agent), sid, meta))
    return [(sid, meta) for rank, sid, meta in near if rank == min(near)[0]]


def execute(desktops, argv, sid=None, out=None):
    """Runs argv there and passes on what it prints and how it ends."""
    out = out or sys.stdout
    mine = [(s, m) for s, m in find(desktops) if sid in (None, s)]
    if len(mine) != 1:
        print(NO_DESKTOP if not mine else "You have more than one desktop. Name it with --id: " + ", ".join(s for s, _ in mine), file=sys.stderr)
        return 1
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
        try:
            s.connect(str(Path(mine[0][1]) / SOCKET))
        except PermissionError:
            print(NOT_REACHED, file=sys.stderr)
            return 1
        except OSError:
            print(NO_DESKTOP, file=sys.stderr)
            return 1
        s.sendall((json.dumps({"argv": argv, "cwd": os.path.realpath(os.getcwd())}) + "\n").encode())
        with s.makefile("r", encoding="utf-8") as lines:
            for line in lines:
                said = json.loads(line)
                if "out" in said:
                    out.write(said["out"])
                    out.flush()
                elif "exit" in said:
                    return said["exit"] if said["exit"] >= 0 else 128 - said["exit"]
                else:
                    print(said["error"], file=sys.stderr)
                    return 1
    print("The desktop stopped.", file=sys.stderr)
    return 1
