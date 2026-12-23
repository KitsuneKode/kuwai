"""The live desktop behind kuwai act: Hyprland's two sockets, kuwai's shell over qs ipc, wpctl, playerctl.

Nothing here runs at rest: a process connects to socket2 only while a step waits for its event.
Every value reaches a command as an argument; the one string that reaches Hyprland (a dispatch)
is built by kuwai_act from enumerated, pattern-checked values.
"""
import configparser
import hashlib
import json
import os
import re
import select
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

import kuwai_desk as deskmod

SOCK_TIMEOUT_S = 2.0
IPC_TIMEOUT_S = 5.0
TOOL_TIMEOUT_S = 2.0
BUTTON_TIMEOUT_S = 5.0
LAZY_TREE_S = 0.35
MAX_REPLY = 4 * 1024 * 1024
VOLUME_RE = re.compile(r"Volume:\s*([0-9]{1,3}(?:\.[0-9]+)?)(\s*\[MUTED\])?\s*")


def helper_reply(argv, env, timeout):
    deadline = time.monotonic() + timeout
    try:
        with subprocess.Popen(argv, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL) as process:
            try:
                data = bytearray()
                while True:
                    left = deadline - time.monotonic()
                    if left <= 0 or not select.select([process.stdout], [], [], left)[0]:
                        return 127, ""
                    chunk = os.read(process.stdout.fileno(), 65536)
                    if not chunk:
                        code = process.wait(timeout=max(0, deadline - time.monotonic()))
                        return code, data.decode("utf-8")
                    if len(data) + len(chunk) > MAX_REPLY:
                        return 127, ""
                    data.extend(chunk)
            finally:
                if process.poll() is None:
                    process.kill()
    except (OSError, subprocess.TimeoutExpired, UnicodeDecodeError):
        return 127, ""


def _home(env):
    return Path(env.get("HOME") or "/nonexistent")


def state_dir(env):
    return Path(env.get("XDG_STATE_HOME") or _home(env) / ".local/state") / "kuwai"


def runtime_dir(env):
    return Path(env.get("XDG_RUNTIME_DIR") or "/nonexistent")


def read_kstate(path):
    out = {}
    try:
        text = Path(path).read_text(errors="replace")
    except OSError:
        return out
    for line in text.splitlines():
        m = re.match(r"^([\w.\-]+)=(.*)$", line)
        if m:
            out[m.group(1)] = m.group(2)
    return out


def read_json(path):
    try:
        d = json.loads(Path(path).read_text())
    except (OSError, ValueError):
        return None
    return d if isinstance(d, dict) else None


def app_dirs(env):
    home = Path(env.get("XDG_DATA_HOME") or _home(env) / ".local/share")
    dirs = [home] + [Path(d) for d in (env.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":") if d]
    return [d / "applications" for d in dirs]


def scan_apps(env):
    """Installed desktop entries a person can open: [{"id", "name", "startup_class"}], the user's own first."""
    seen = {}
    for d in app_dirs(env):
        try:
            files = sorted(d.rglob("*.desktop"))
        except OSError:
            continue
        for f in files:
            try:
                did = str(f.relative_to(d)).replace("/", "-")[: -len(".desktop")]
            except ValueError:
                continue
            if did in seen or not deskmod.DESKTOP_ID.match(did):
                continue
            cp = configparser.RawConfigParser(interpolation=None, strict=False)
            try:
                cp.read_string(f.read_text(encoding="utf-8", errors="replace"))
            except (OSError, configparser.Error, UnicodeError):
                continue
            if not cp.has_section("Desktop Entry"):
                seen[did] = None
                continue
            e = cp["Desktop Entry"]
            hidden = e.get("NoDisplay", "false").lower() == "true" or e.get("Hidden", "false").lower() == "true" \
                or e.get("Type", "Application") != "Application" or not e.get("Exec", "").strip()
            seen[did] = None if hidden else {"id": did, "name": e.get("Name", "").strip()[:80],
                                             "startup_class": e.get("StartupWMClass", "").strip()[:80]}
    return sorted((a for a in seen.values() if a), key=lambda a: a["id"])


def _dir_marks(env):
    marks = {}
    for d in app_dirs(env):
        for root, dirs, _ in os.walk(d):
            try:
                marks[root] = os.stat(root).st_mtime_ns
            except OSError:
                pass
    return marks


def cached_apps(env, cache_path):
    """scan_apps, kept between calls until a folder of desktop entries changes."""
    marks = _dir_marks(env)
    try:
        doc = json.loads(Path(cache_path).read_text())
        apps = doc.get("apps")
        if (doc.get("v") == 1 and doc.get("marks") == marks and isinstance(apps, list)
                and all(isinstance(a, dict) and all(isinstance(a.get(k), str) for k in ("id", "name", "startup_class"))
                        and deskmod.DESKTOP_ID.fullmatch(a["id"]) for a in apps)):
            return apps
    except (OSError, ValueError, AttributeError, KeyError):
        pass
    apps = scan_apps(env)
    try:
        folder = Path(cache_path).parent
        folder.mkdir(mode=0o700, parents=True, exist_ok=True)
        fd, name = tempfile.mkstemp(dir=folder)
        try:
            with os.fdopen(fd, "w") as tmp:
                json.dump({"v": 1, "marks": marks, "apps": apps}, tmp)
            os.replace(name, cache_path)
        finally:
            Path(name).unlink(missing_ok=True)
    except OSError:
        pass
    return apps


class Watch:
    def __init__(self, path):
        self.path = path
        self.sock = None
        self.buf = b""

    def __enter__(self):
        try:
            s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s.settimeout(SOCK_TIMEOUT_S)
            s.connect(str(self.path))
            s.setblocking(False)
            self.sock = s
        except OSError:
            self.sock = None
        return self

    def __exit__(self, *exc):
        if self.sock:
            self.sock.close()
        self.sock = None
        return False

    def next(self, timeout_s, wanted=()):
        """The next event Hyprland reports among `wanted` (any when empty), or None at the timeout."""
        deadline = time.monotonic() + max(0.0, timeout_s)
        while True:
            while b"\n" in self.buf:
                line, self.buf = self.buf.split(b"\n", 1)
                name = line.split(b">>", 1)[0].decode("ascii", "replace")
                if not wanted or name in wanted:
                    return name
            left = deadline - time.monotonic()
            if left <= 0:
                return None
            if self.sock is None:
                time.sleep(left)
                return None
            r, _, _ = select.select([self.sock], [], [], left)
            if not r:
                return None
            try:
                chunk = self.sock.recv(65536)
            except OSError:
                chunk = b""
            if not chunk:
                self.sock.close()
                self.sock = None
                continue
            self.buf += chunk


class LiveBackend:
    def __init__(self, env=None, root=None):
        self.env = dict(os.environ if env is None else env)
        self.root = Path(root) if root else Path(__file__).resolve().parents[1]
        self.rt = runtime_dir(self.env)
        sig = self.env.get("HYPRLAND_INSTANCE_SIGNATURE") or ""
        self.hypr = self.rt / "hypr" / sig if re.match(r"^[A-Za-z0-9_]{1,128}$", sig) else None
        self.state = state_dir(self.env)
        self._kstate = {}
        self._apps = None
        self._shell = None

    def _req(self, cmd):
        if self.hypr is None:
            raise OSError("no compositor")
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.settimeout(SOCK_TIMEOUT_S)
        try:
            s.connect(str(self.hypr / ".socket.sock"))
            s.sendall(cmd.encode())
            out = b""
            while True:
                b = s.recv(65536)
                if not b:
                    break
                out += b
        finally:
            s.close()
        return out.decode("utf-8", "replace")

    def _jq(self, what, default):
        try:
            return json.loads(self._req("j/" + what))
        except (OSError, ValueError):
            return default

    def snapshot(self):
        self._kstate = read_kstate(self.state / "state")
        return {
            "monitors": self._jq("monitors", []),
            "workspaces": self._jq("workspaces", []),
            "clients": self._jq("clients", []),
            "activewindow": self._jq("activewindow", {}),
            "kstate": self._kstate,
            "session": read_json(self.rt / "kuwai" / "session.json"),
            "now_ms": self.wall_ms(),
        }

    def has_kuwai_lua(self):
        return "workspace_model" in self._kstate

    def dispatch(self, lua):
        try:
            return self._req("dispatch " + lua).strip() == "ok"
        except OSError:
            return False

    def watch(self):
        return Watch(self.hypr / ".socket2.sock" if self.hypr else Path("/nonexistent"))

    def now(self):
        return time.monotonic()

    def wall_ms(self):
        return int(time.time() * 1000)

    def apps(self):
        if self._apps is None:
            cache = Path(self.env.get("XDG_CACHE_HOME") or _home(self.env) / ".cache") / "kuwai" / "act-apps.json"
            self._apps = cached_apps(self.env, cache)
        return self._apps

    def shell_dir(self):
        if self._shell:
            return self._shell
        cands = []
        if self.env.get("KUWAI_SHELL_DIR"):
            cands.append(Path(self.env["KUWAI_SHELL_DIR"]))
        try:
            pid = (self.rt / "kuwai" / "shell.pid").read_text().strip()
            argv = Path("/proc", pid, "cmdline").read_bytes().split(b"\0") if pid.isdigit() else []
            if b"-p" in argv and argv.index(b"-p") + 1 < len(argv):
                cands.append(Path(argv[argv.index(b"-p") + 1].decode(errors="replace")))
        except OSError:
            pass
        cands += [self.root / "shell", _home(self.env) / ".local/share/kuwai/shell"]
        self._shell = next((c for c in cands if (c / "shell.qml").is_file()), cands[-1])
        return self._shell

    def _env(self):
        e = dict(self.env)
        e["LC_ALL"] = "C.UTF-8"
        return e

    def ipc(self, target, fn, *args):
        argv = ["qs", "ipc", "-p", str(self.shell_dir()), "call", str(target), str(fn), *map(str, args)]
        code, out = helper_reply(argv, self._env(), IPC_TIMEOUT_S)
        return code == 0, out

    def shell_running(self):
        return read_json(self.rt / "kuwai" / "session.json") is not None

    def _tool(self, argv, timeout=TOOL_TIMEOUT_S):
        return helper_reply(argv, self._env(), timeout)

    def volume(self):
        code, out = self._tool(["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"])
        m = VOLUME_RE.fullmatch(out) if code == 0 else None
        if not m:
            return None
        return {"level": int(round(float(m.group(1)) * 100)), "muted": bool(m.group(2))}

    def set_volume(self, level):
        level = max(0, min(100, int(level)))
        return self._tool(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", "%.2f" % (level / 100.0)])[0] == 0

    def set_mute(self, on):
        return self._tool(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "1" if on else "0"])[0] == 0

    def media(self):
        code, status = self._tool(["playerctl", "status"])
        if code != 0 or not status.strip():
            return None
        _, track = self._tool(["playerctl", "metadata", "--format", "{{mpris:trackid}}"])
        return {"status": status.strip().split("\n")[0][:16],
                "track": hashlib.sha256(track.strip().encode()).hexdigest()[:12]}

    def media_cmd(self, cmd):
        if cmd not in ("play", "pause", "play-pause", "next", "previous"):
            return False
        return self._tool(["playerctl", cmd])[0] == 0

    def dnd(self):
        ok, out = self.ipc("notifs", "isDnd")
        return out.strip() == "true" if ok and out.strip() in ("true", "false") else None

    def set_dnd(self, on):
        return self.ipc("notifs", "setDnd", "true" if on else "false")[0]

    def _ipc_doc(self, *call):
        ok, out = self.ipc(*call)
        try:
            return json.loads(out) if ok else None
        except ValueError:
            return None

    def awake(self):
        doc = self._ipc_doc("caffeine", "status")
        return doc.get("on") is True if isinstance(doc, dict) else None

    def set_awake(self, on):
        return self.ipc("caffeine", "on", "")[0] if on else self.ipc("caffeine", "off")[0]

    def timers(self):
        doc = self._ipc_doc("timer", "list")
        return [t for t in doc if isinstance(t, dict) and type(t.get("id")) is int] if isinstance(doc, list) else []

    def start_timer(self, seconds):
        ok, out = self.ipc("timer", "start", f"{int(seconds)}s", "")
        return ok and out.startswith("timer:")

    def cancel_timer(self, timer):
        ok, out = self.ipc("timer", "drop", str(int(timer)))
        return ok and out.strip() == "true"

    def agent_waiting(self):
        doc = self._ipc_doc("agents", "state")
        return bool(isinstance(doc, dict) and doc.get("next"))

    def appearance(self):
        code, out = self._tool([str(self.root / "bin/kuwai-settings"), "get", "appearance"])
        try:
            mode = json.loads(out) if code == 0 else None
        except ValueError:
            return None
        return mode if mode in ("dark", "light", "auto") else None

    def set_appearance(self, mode):
        return mode in ("dark", "light", "auto") and self._tool([str(self.root / "bin/kuwai-settings"), "set", "appearance", mode])[0] == 0

    def _button(self, verb, win, label, seen=""):
        code, out = self._tool([sys.executable, "-I", str(self.root / "lib/kuwai_kuu_click.py"), verb, str(win["pid"]),
                                *(str(n) for n in win["size"]), label] + ([seen] if seen else []), timeout=BUTTON_TIMEOUT_S)
        try:
            doc = json.loads(out) if code == 0 else None
        except ValueError:
            return None
        return doc if isinstance(doc, dict) else None

    def find_button(self, win, label):
        doc = self._button("find", win, label) if win else None
        if win and not doc:
            time.sleep(LAZY_TREE_S)
            doc = self._button("find", win, label)
        return doc if doc and isinstance(doc.get("label"), str) and isinstance(doc.get("seen"), str) else None

    def press_button(self, win, button):
        doc = self._button("press", win, button["label"], button["seen"])
        return bool(doc and doc.get("sent") is True)
