"""One agent's question, held open between its hook and the island.

The shell runs `serve`. A hook connects to a private socket, says what its agent wants to do and waits. The
answer reaches the helper only through the shell's own pipe, never through the socket. A connection that
ends for any reason is no decision, so the agent asks in its own terminal. docs/THREATS.md has the reasons.
"""
import hashlib
import hmac
import json
import os
import select
import selectors
import signal
import socket
import stat
import struct
import sys
import time

WAIT_S = 45.0
HELD_S = 2.0
READ_S = 2.0
LINE_MAX = 64 * 1024
MAX_OPEN = 16
MAX_CLIENTS = 32
IDS = frozenset("0123456789abcdef")
FIELDS = {"id": 32, "sid": 160, "agent": 32, "tool": 64, "kind": 16, "what": 4000, "cwd": 4096, "project": 200, "title": 200, "pane": 40}


def socket_path(env=None):
    env = os.environ if env is None else env
    base = env.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
    return os.path.join(base, "kuwai", "agent-ask.sock")


def private(path, kind, mode):
    st = os.lstat(path)
    if not kind(st.st_mode) or st.st_uid != os.getuid() or stat.S_IMODE(st.st_mode) & 0o777 != mode:
        raise PermissionError("not private: " + path)


def peer(conn):
    return struct.unpack("3i", conn.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, struct.calcsize("3i")))


def seal(doc):
    """Ties an answer to the exact words that were shown."""
    text = json.dumps([doc[k] for k in ("id", "agent", "kind", "tool", "what", "hold", "cut")])
    return hashlib.sha256(text.encode()).hexdigest()


def line(doc):
    return (json.dumps(doc, separators=(",", ":")) + "\n").encode()


def connect(path):
    private(os.path.dirname(path), stat.S_ISDIR, 0o700)
    private(path, stat.S_ISSOCK, 0o600)
    conn = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM | socket.SOCK_CLOEXEC)
    conn.settimeout(HELD_S)
    conn.connect(path)
    if peer(conn)[1] != os.getuid():
        raise PermissionError("not the owner's")
    return conn


def read_line(conn, got, until, still_wanted):
    """One whole message, or None at the end of the connection, the time, or the wish to know. `got` keeps what came after it."""
    watch = select.poll()
    watch.register(conn, select.POLLIN)
    try:
        watch.register(1, 0)
    except (OSError, ValueError):
        return None
    while b"\n" not in got:
        left = until - time.monotonic()
        if left <= 0 or not still_wanted() or len(got) > LINE_MAX:
            return None
        for fd, what in watch.poll(min(left, 0.5) * 1000):
            if fd == 1:
                return None
            if what:
                more = conn.recv(4096)
                if not more:
                    return None
                got += more
    raw, _, rest = bytes(got).partition(b"\n")
    got[:] = rest
    try:
        doc = json.loads(raw)
    except ValueError:
        return None
    return doc if isinstance(doc, dict) and time.monotonic() < until else None


def ask(doc, say, still_wanted=lambda: True, path=None, wait=WAIT_S):
    """Shows one question on the island and passes a yes or no to `say`. True only when that was done."""
    until = time.monotonic() + wait
    doc = {**doc, "id": os.urandom(16).hex()}
    message = line(doc)
    if len(message) > LINE_MAX:
        return False
    with connect(path or socket_path()) as conn:
        conn.sendall(message)
        got = bytearray()
        held = read_line(conn, got, min(until, time.monotonic() + HELD_S), still_wanted)
        if not held or held.get("held") != doc["id"]:
            return False
        said = read_line(conn, got, until, still_wanted)
        choice = said.get("choice") if said else None
        if choice not in ("allow", "deny") or said.get("id") != doc["id"]:
            return False
        if not hmac.compare_digest(str(said.get("seal")).encode(), seal(doc).encode()) or choice == "allow" and doc["cut"]:
            return False
        say(choice)
        try:
            conn.sendall(line({"took": doc["id"]}))
        except OSError:
            pass
        return True


def cleaned(raw):
    """The question as the helper keeps it, or None when it isn't one this version understands in full."""
    try:
        doc = json.loads(raw)
    except (ValueError, RecursionError):
        return None
    if not isinstance(doc, dict) or set(doc) != {*FIELDS, "hold", "cut", "waits"}:
        return None
    if any(not isinstance(doc[k], str) or len(doc[k]) > most for k, most in FIELDS.items()):
        return None
    if any(not isinstance(doc[k], bool) for k in ("hold", "cut", "waits")):
        return None
    if len(doc["id"]) != 32 or not set(doc["id"]) <= IDS or not doc["sid"] or not doc["what"].strip():
        return None
    return doc if doc["kind"] in ("command", "write", "read", "network") else None


def parents(pid):
    out = []
    while pid > 1 and len(out) < 15:
        out.append(pid)
        try:
            with open(f"/proc/{pid}/stat", encoding="utf-8", errors="replace") as f:
                st = f.read()
            pid = int(st[st.rindex(")") + 2:].split()[1])
        except (OSError, ValueError, IndexError):
            break
    return out


def bind(path):
    """The listening socket, or None when another shell already has it."""
    home = os.path.dirname(path)
    os.makedirs(home, mode=0o700, exist_ok=True)
    st = os.lstat(home)
    if not stat.S_ISDIR(st.st_mode) or st.st_uid != os.getuid():
        raise PermissionError("not private: " + home)
    if stat.S_IMODE(st.st_mode) != 0o700:
        os.chmod(home, 0o700)
    if os.path.lexists(path):
        st = os.lstat(path)
        if not stat.S_ISSOCK(st.st_mode) or st.st_uid != os.getuid():
            raise PermissionError("something else is at " + path)
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as probe:
            probe.settimeout(0.5)
            try:
                probe.connect(path)
                return None
            except OSError:
                os.unlink(path)
    before = os.umask(0o177)
    try:
        srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM | socket.SOCK_CLOEXEC)
        srv.bind(path)
    finally:
        os.umask(before)
    srv.listen(MAX_CLIENTS)
    srv.setblocking(False)
    return srv


class Client:
    def __init__(self, conn, pid):
        self.conn, self.pid, self.got = conn, pid, b""
        self.doc, self.choice, self.held = None, "", False
        self.until = time.monotonic() + READ_S


class Server:
    def __init__(self, srv, out, wait=WAIT_S):
        self.srv, self.out, self.wait = srv, out, wait
        self.sel = selectors.DefaultSelector()
        self.sel.register(srv, selectors.EVENT_READ, "new")
        self.clients = {}
        self.used = set()

    def tell(self, doc):
        self.out.write(json.dumps(doc) + "\n")
        self.out.flush()

    def publish(self):
        self.tell({"event": "asks", "asks": [c.shown for c in self.clients.values() if c.doc and not c.choice]})

    def find(self, ident):
        return next((c for c in self.clients.values() if c.doc and c.doc["id"] == ident), None)

    def drop(self, client, why="gone"):
        if self.clients.pop(client.conn.fileno(), None) is None:
            return
        self.sel.unregister(client.conn)
        client.conn.close()
        if client.doc:
            self.tell({"event": "done", "id": client.doc["id"], "ok": False, "choice": client.choice, "why": why})
            self.publish()

    def accept(self):
        try:
            conn, _ = self.srv.accept()
        except OSError:
            return
        pid, uid, _ = peer(conn)
        if uid != os.getuid() or pid <= 0 or len(self.clients) >= MAX_CLIENTS:
            conn.close()
            return
        conn.setblocking(False)
        client = self.clients[conn.fileno()] = Client(conn, pid)
        self.sel.register(conn, selectors.EVENT_READ, client)

    def heard(self, client):
        try:
            more = client.conn.recv(LINE_MAX)
        except BlockingIOError:
            return
        except OSError:
            more = b""
        if not more:
            return self.drop(client)
        client.got += more
        if len(client.got) > LINE_MAX:
            return self.drop(client)
        if b"\n" not in client.got:
            return
        raw, _, client.got = client.got.partition(b"\n")
        if client.choice:
            return self.took(client, raw)
        doc = None if client.doc or client.got else cleaned(raw)
        if not doc or doc["id"] in self.used or self.twice(doc) or sum(1 for c in self.clients.values() if c.doc) >= MAX_OPEN:
            return self.drop(client)
        self.used.add(doc["id"])
        client.doc, client.until = doc, time.monotonic() + HELD_S
        now = time.time()
        client.shown = {**doc, "ancestors": parents(client.pid), "since": now, "until": now + self.wait}
        self.publish()

    def twice(self, doc):
        """The same session asking the same thing again while the first is open: one card, the second asks for itself."""
        return any(c.doc and all(c.doc[k] == doc[k] for k in ("sid", "tool", "what")) for c in self.clients.values())

    def took(self, client, raw):
        try:
            ok = json.loads(raw).get("took") == client.doc["id"]
        except (ValueError, AttributeError):
            ok = False
        if not ok:
            return self.drop(client)
        self.tell({"event": "done", "id": client.doc["id"], "ok": True, "choice": client.choice, "why": ""})
        client.doc = None
        self.drop(client)

    def send(self, client, doc):
        try:
            client.conn.sendall(line(doc))
            return True
        except OSError:
            self.drop(client)
            return False

    def told(self, raw):
        """One line from the shell. Whatever isn't an exact, first answer to an open question changes nothing."""
        try:
            said = json.loads(raw)
        except (ValueError, RecursionError):
            return
        if not isinstance(said, dict):
            return
        client = self.find(said.get("id"))
        if not client or client.choice:
            if said.get("do") == "answer":
                self.tell({"event": "done", "id": str(said.get("id") or "")[:32], "ok": False, "choice": "", "why": "gone"})
            return
        do = said.get("do")
        if do == "pass":
            self.drop(client, "passed")
        elif do == "hold" and not client.held:
            if self.send(client, {"held": client.doc["id"]}):
                client.held, client.until = True, time.monotonic() + self.wait
        elif do == "answer":
            self.answer(client, said)

    def answer(self, client, said):
        choice, doc = said.get("choice"), client.doc
        if choice not in ("allow", "deny") or not client.held or time.monotonic() >= client.until:
            return self.drop(client, "gone")
        if said.get("what") != doc["what"] or choice == "allow" and doc["cut"]:
            return self.drop(client, "changed")
        client.choice = choice
        if self.send(client, {"id": doc["id"], "choice": choice, "seal": seal(doc)}):
            client.until = time.monotonic() + HELD_S
            self.publish()

    def late(self):
        now = time.monotonic()
        for client in [c for c in self.clients.values() if c.until <= now]:
            self.drop(client, "gone" if client.choice else "late")

    def run(self, stdin):
        os.set_blocking(stdin, False)
        self.sel.register(stdin, selectors.EVENT_READ, "shell")
        self.publish()
        said = b""
        while True:
            ends = [c.until for c in self.clients.values()]
            for key, _ in self.sel.select(max(0.0, min(ends) - time.monotonic()) if ends else None):
                if key.data == "new":
                    self.accept()
                elif key.data == "shell":
                    more = os.read(stdin, 65536)
                    said += more
                    if not more or len(said) > 4 * LINE_MAX:
                        return
                    *whole, said = said.split(b"\n")
                    for raw in whole:
                        self.told(raw)
                elif key.data.conn.fileno() in self.clients:
                    self.heard(key.data)
            self.late()


def serve(path=None, wait=WAIT_S):
    path = path or socket_path()
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    srv = bind(path)
    if srv is None:
        return 3
    mine = os.lstat(path)
    try:
        Server(srv, sys.stdout, wait).run(sys.stdin.fileno())
    except BrokenPipeError:
        pass
    finally:
        try:
            now = os.lstat(path)
            if (now.st_dev, now.st_ino) == (mine.st_dev, mine.st_ino):
                os.unlink(path)
        except OSError:
            pass
    return 0
