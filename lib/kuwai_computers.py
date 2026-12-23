"""Computers you already reach over SSH: which ones, whether they answer, what they are doing.

~/.ssh/config is read, never written, and nothing from it but names, addresses and ports leaves this
file. Every connection is OpenSSH's own, through one shared connection per computer that is asked for
in a terminal, so a password or a new host key is only ever answered there."""
import errno
import fcntl
import fnmatch
import glob
import json
import os
import re
import shlex
import socket
import subprocess
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

CONFIG_MAX = 256 * 1024
DEPTH_MAX = 8
COMPUTERS_MAX = 64
EVENTS_KEPT = 20
PANES_MAX = 256
SHOWN_AFTER_S = 5.0
SESSION = "kuwai"
NAME = re.compile(r"^[A-Za-z0-9_][A-Za-z0-9_.:@%-]{0,127}$")
CONTROL = re.compile(r"[\x00-\x1f\x7f-\x9f\u200b-\u200f\u2028-\u202e\u2066-\u2069]+")
FORGES = {"github.com", "ssh.github.com", "gist.github.com", "gitlab.com", "altssh.gitlab.com", "bitbucket.org",
          "altssh.bitbucket.org", "codeberg.org", "git.sr.ht", "aur.archlinux.org", "ssh.dev.azure.com",
          "vs-ssh.visualstudio.com", "hf.co", "gitea.com", "salsa.debian.org"}
SHELLS = {"bash", "zsh", "fish", "sh", "dash", "ksh", "mksh", "nu", "elvish", "tcsh", "csh", "xonsh", "ash", "pwsh", "login"}
INTERACTIVE = {"vim", "nvim", "vi", "nano", "micro", "emacs", "hx", "helix", "less", "more", "most", "man", "htop", "btop",
               "top", "ssh", "mosh", "mosh-client", "tmux", "screen", "zellij", "watch", "tail", "journalctl", "fzf", "lazygit",
               "ranger", "nnn", "yazi", "lf", "mc", "gdb", "psql", "mysql", "sqlite3", "redis-cli"}


def clean(text, most=80):
    return " ".join(CONTROL.sub(" ", str(text)).split())[:most]


def runtime_dir():
    base = os.environ.get("XDG_RUNTIME_DIR")
    if not base:
        raise RuntimeError("no runtime folder")
    path = Path(base) / "kuwai"
    path.mkdir(mode=0o700, parents=True, exist_ok=True)
    return path


def links_dir():
    path = runtime_dir() / "ssh"
    path.mkdir(mode=0o700, exist_ok=True)
    info = path.lstat()
    if not path.is_dir() or path.is_symlink() or info.st_uid != os.getuid() or info.st_mode & 0o077:
        raise RuntimeError("the connection folder isn't private")
    return path


def prefs_path():
    base = os.environ.get("XDG_STATE_HOME") or str(Path.home() / ".local/state")
    return Path(base) / "kuwai" / "computers.json"


def write_private(path, data):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.")
    try:
        with os.fdopen(fd, "w") as f:
            json.dump(data, f, separators=(",", ":"))
        os.replace(tmp, path)
    except BaseException:
        Path(tmp).unlink(missing_ok=True)
        raise


def read_json(path):
    try:
        data = json.loads(path.read_text())
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def config_lines(path, scope=None, depth=0):
    """(patterns, key, value) for every setting, in ssh's own order. A Match block is skipped: deciding one can run a command."""
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read(CONFIG_MAX)
    except OSError:
        return
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        m = re.match(r"([A-Za-z0-9]+)(?:\s*=\s*|\s+)(.*)$", line)
        if not m:
            continue
        key = m.group(1).lower()
        try:
            words = shlex.split(m.group(2), comments=True)
        except ValueError:
            words = m.group(2).split()
        if not words:
            continue
        if key == "host":
            scope = tuple(words)
            yield scope, "host", words
        elif key == "match":
            scope = ()
        elif key == "include" and depth < DEPTH_MAX and scope != ():
            for word in words:
                where = os.path.expanduser(word)
                if not os.path.isabs(where):
                    where = os.path.join(os.path.expanduser("~/.ssh"), where)
                for found in sorted(glob.glob(where)):
                    yield from config_lines(found, scope, depth + 1)
        elif scope != ():
            yield scope, key, words


def applies(patterns, name):
    if patterns is None:
        return True
    if any(p.startswith("!") and fnmatch.fnmatchcase(name, p[1:]) for p in patterns):
        return False
    return any(not p.startswith("!") and fnmatch.fnmatchcase(name, p) for p in patterns)


def computers(config=None):
    lines = list(config_lines(config or os.path.expanduser("~/.ssh/config")))
    names = []
    for _, key, words in lines:
        if key == "host":
            names += [w for w in words if NAME.match(w) and "%" not in w and w not in names]
    out = []
    for name in names[:COMPUTERS_MAX * 2]:
        def first(key):
            return next((words[0] for scope, k, words in lines if k == key and applies(scope, name)), "")
        host = first("hostname").replace("%h", name) or name
        user, port, jump = first("user"), first("port"), first("proxyjump")
        if host.lower() in FORGES or user == "git":
            continue
        via = clean(jump.split(",")[-1]) if jump and jump.lower() != "none" else ""
        if not via and first("proxycommand").lower() not in ("", "none"):
            via = "a proxy"
        out.append({"name": name, "host": clean(host, 255), "user": clean(user, 64), "via": via,
                    "port": int(port) if port.isdigit() and 0 < int(port) < 65536 else 22})
    return out[:COMPUTERS_MAX]


def find(name):
    found = next((c for c in computers() if c["name"] == name), None)
    if not found:
        raise LookupError(name)
    return found


def hidden():
    names = read_json(prefs_path()).get("hidden")
    return {n for n in names if isinstance(n, str)} if isinstance(names, list) else set()


def set_hidden(name, on):
    names = hidden()
    (names.add if on else names.discard)(name)
    write_private(prefs_path(), {"hidden": sorted(names)})


def answers(computer, timeout=3.0):
    """Whether its SSH port takes a connection. Nothing is said to it and no sign-in is tried."""
    if computer["via"]:
        return None
    try:
        socket.create_connection((computer["host"], computer["port"]), timeout=timeout).close()
        return True
    except (OSError, UnicodeError):
        return False


def listing(probe=False):
    away = hidden()
    rows = [dict(c, hidden=c["name"] in away) for c in computers()]
    if probe:
        asked = [r for r in rows if not r["hidden"]]
        with ThreadPoolExecutor(max_workers=16) as pool:
            for row, up in zip(asked, pool.map(answers, asked)):
                row["up"] = up
    return rows


def started_at(pid):
    try:
        words = Path(f"/proc/{int(pid)}/stat").read_text().rpartition(")")[2].split()
        return "" if words[0] in "ZX" else words[19]
    except (OSError, ValueError, IndexError):
        return ""


def alive(mark):
    return bool(isinstance(mark, list) and len(mark) == 2 and mark[1] and started_at(mark[0]) == mark[1])


def me():
    return [os.getpid(), started_at(os.getpid())]


def family(pid=None):
    out, pid = [], pid or os.getpid()
    while pid > 1 and len(out) < 16:
        out.append(pid)
        try:
            pid = int(Path(f"/proc/{pid}/stat").read_text().rpartition(")")[2].split()[1])
        except (OSError, ValueError, IndexError):
            break
    return out


def live_path():
    return runtime_dir() / "computers.json"


def live():
    data = read_json(live_path())
    rows = data.get("computers")
    events = data.get("events")
    return {"computers": rows if isinstance(rows, dict) else {}, "events": events if isinstance(events, list) else []}


def change(name=None, event=None, **fields):
    """Update one computer's live row (None drops a field), drop rows nothing stands behind, and add an event."""
    with open(runtime_dir() / "computers.lock", "a") as gate:
        fcntl.flock(gate, fcntl.LOCK_EX)
        data = before = live()
        rows = {k: dict(v) for k, v in data["computers"].items() if isinstance(v, dict)}
        if name:
            row = rows.setdefault(name, {})
            for key, value in fields.items():
                if value is None:
                    row.pop(key, None)
                else:
                    row[key] = value
        kept = {}
        for key, row in rows.items():
            for part in ("window", "watch"):
                if part in row and not alive(row[part]):
                    row.pop(part)
                    row.pop("pids", None) if part == "window" else [row.pop(k, None) for k in ("command", "since", "more")]
            if "window" in row or "watch" in row:
                kept[key] = row
        events = list(data["events"])
        if event:
            events.append({"id": f"{time.time_ns():x}", "name": name, "at": int(time.time() * 1000), **event})
        after = {"computers": kept, "events": events[-EVENTS_KEPT:]}
        if after != before:
            write_private(live_path(), after)
        return after


OURS = ("-o", "ControlMaster=no", "-o", "PermitLocalCommand=no", "-o", "RemoteCommand=none", "-o", "ClearAllForwardings=yes")
QUIET = ("-T", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=yes", "-o", "ForwardAgent=no", "-o", "ForwardX11=no",
         "-o", "ConnectTimeout=8")


def path_option():
    return ["-o", f"ControlPath={links_dir()}/%C"]


def through(name, *options, remote=()):
    """An ssh command for a computer from the config. The name is checked, and the remote words are ours, never a person's."""
    if not NAME.match(name):
        raise ValueError("not a computer's name")
    return ["ssh", *path_option(), *options, "--", name, *remote]


def connected(name):
    return subprocess.run(through(name, "-O", "check"), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                          stderr=subprocess.DEVNULL, timeout=10).returncode == 0


def connect_command(name, ask):
    return through(name, "-M", "-N", "-f", "-o", "ControlPersist=no", "-o", "RemoteCommand=none", "-o", "PermitLocalCommand=no",
                   "-o", "ServerAliveInterval=10", "-o", "ServerAliveCountMax=3", "-o", "ConnectTimeout=8",
                   "-o", f"BatchMode={'no' if ask else 'yes'}")


def connect(name, ask=False):
    """"" when connected, else why not. Asking belongs to a terminal; without one, only keys that need no question are tried."""
    if connected(name):
        return ""
    if ask:
        return "" if subprocess.run(connect_command(name, True)).returncode == 0 else "failed"
    log = tempfile.TemporaryFile()
    done = subprocess.run(connect_command(name, False), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=log)
    log.seek(0)
    return "" if done.returncode == 0 else reason(log.read(8192).decode("utf-8", "replace"))


def disconnect(name):
    subprocess.run(through(name, "-O", "exit"), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                   stderr=subprocess.DEVNULL, timeout=10)


def reason(said):
    for word, pattern in (("identity", r"Host key verification failed|REMOTE HOST IDENTIFICATION|No .* host key is known"),
                          ("signin", r"Permission denied|Too many authentication failures|sign_and_send_pubkey"),
                          ("space", r"No space left|Disk quota exceeded"),
                          ("reach", r"timed out|refused|No route to host|unreachable|Could not resolve|Name or service not known"
                                    r"|Connection (closed|reset)|Broken pipe|lost connection|not responding")):
        if re.search(pattern, said):
            return word
    return "failed"


class Pane:
    """One terminal on the other computer: turns what tmux reports into 'finished' and 'needs you'."""

    def __init__(self):
        self.label = ""
        self.since = 0.0
        self.bell = None

    @property
    def counts(self):
        return self.label != "" and self.label not in INTERACTIVE

    def see(self, fields, now):
        running, status, began, ended, bell, command = fields
        command = clean(command, 40)
        shell = command.lstrip("-") in SHELLS or command == ""
        tells = began != ""
        busy = running == "1" if tells else not shell
        rung = int(bell) if bell.isdigit() else 0
        out = None
        if busy and not self.label:
            self.label, self.since = ("Command" if shell else command), now
        elif busy and self.label == "Command" and not shell:
            self.label = command
        elif not busy and self.label:
            if self.counts:
                code = int(status) if tells and re.fullmatch(r"-?\d{1,4}", status) else None
                spent = int(ended) - int(began) if tells and ended.isdigit() and began.isdigit() else now - self.since
                out = {"kind": "done", "command": self.label, "status": code, "seconds": round(max(0, spent), 1)}
            self.label = ""
        if self.bell is not None and rung > self.bell and busy and self.counts:
            out = {"kind": "needs", "command": self.label}
        self.bell = rung
        return out


FIELDS = "|".join(f"#{{{n}}}" for n in ("pane_command_running", "pane_command_status", "pane_command_start_time",
                                       "pane_command_end_time", "@kuwai_bell", "pane_current_command"))
ASK = (f"refresh-client -B 'kuwai:%*:{FIELDS}'\n"
       f"set-hook -t ={SESSION}: alert-bell 'set-option -wF @kuwai_bell \"#{{e|+|:0#{{@kuwai_bell}},1}}\"'\n")
PANES = f"list-panes -s -t ={SESSION}: -F 'kuwai-pane #{{pane_id}}'\n"
CHANGED = re.compile(r"^%subscription-changed kuwai \S+ \S+ \S+ (%\d+) : (.*)$")


class Panes:
    def __init__(self):
        self.all = {}
        self.listed = None

    def feed(self, line, now):
        """(event or None, whether the list of panes has to be asked for again)"""
        m = CHANGED.match(line)
        if m:
            fields = m.group(2).split("|", 5)
            if m.group(1) not in self.all and len(self.all) >= PANES_MAX:
                return None, False
            return (self.all.setdefault(m.group(1), Pane()).see(fields, now) if len(fields) == 6 else None), False
        if line.startswith("kuwai-pane "):
            self.listed = (self.listed or set()) | {line.split(" ", 1)[1].strip()}
        elif line.startswith("%end ") and self.listed is not None:
            self.all = {k: v for k, v in self.all.items() if k in self.listed}
            self.listed = None
        return None, line.startswith(("%layout-change", "%window-close", "%unlinked-window-close"))

    def busy(self):
        return sorted((p for p in self.all.values() if p.counts), key=lambda p: p.since)

    def row(self, now):
        ripe = [p for p in self.busy() if now - p.since >= SHOWN_AFTER_S]
        if not ripe:
            return {"command": None, "since": None, "more": None}
        return {"command": ripe[0].label, "since": int(ripe[0].since * 1000), "more": len(ripe) - 1 or None}

    def next_look(self, now):
        young = [p.since + SHOWN_AFTER_S - now for p in self.busy() if now - p.since < SHOWN_AFTER_S]
        return max(0.05, min(young)) if young else None


def unreachable(error):
    return isinstance(error, OSError) and error.errno in (errno.EPIPE, errno.ECONNRESET)
