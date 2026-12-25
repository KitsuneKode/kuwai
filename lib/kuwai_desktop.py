"""kuwai desktop: a private desktop for one agent, running beside the owner's and never through it.

It is the sandbox's jail (lib/kuwai_sandbox_session.py) with its own small Hyprland and nothing of the
owner's: no Wayland socket, clipboard, session bus, keyring or input device, and a home that is a tmpfs.
So it keeps drawing while the real screen is locked, and nothing in it can unlock that screen.

One agent owns a desktop: a random key, kept as a hash, is needed to see or drive it. The owner may
look at or stop any of them, and take one over; while it is held the agent can neither see nor touch it.
The design and its limits: docs/AGENT-DESKTOP.md.
"""
import argparse
import base64
import contextlib
import fcntl
import hashlib
import json
import os
import re
import secrets
import select
import shutil
import signal
import subprocess
import sys
import threading
import time
from pathlib import Path

import kuwai_leftovers as leftovers
import kuwai_sandbox_session as sbx
import kuwai_scope as scope

TOOL_ROOT = Path(__file__).resolve().parents[1]
ENTRY = TOOL_ROOT / "bin/kuwai-desktop"
MAX_DESKTOPS = 3
DEFAULT_SIZE = "1280x800"
HZ = 30
DEFAULT_IDLE = "20m"
IDLE_RANGE_S = (60, 2 * 3600)
HARD_TTL_S = 12 * 3600
GRACE_S = 60
HOME_BYTES = 768 * 1024 * 1024
TMP_BYTES = 512 * 1024 * 1024
MEMORY_MB = 2048
LIMITS = {"MemoryMax": f"{MEMORY_MB}M", "MemoryHigh": "infinity", "MemorySwapMax": "256M", "CPUQuota": "200%", "TasksMax": "1024"}
MAX_ACTIONS = 20
MAX_TEXT = 4000
MAX_PAUSE_MS = 5000
WATCH_EVERY_S = 0.6
HELD_EVERY_S = 0.12
VIEW_PREFIX = "agent-view-"
SYSTEM_BIN = Path("/usr/bin")
MAX_SELECTION = 8192
AGENT_IDLE = "2h"
SYSTEM_ROOTS = ("/etc", "/proc", "/sys", "/dev", "/run", "/boot", "/root", "/usr", "/var", "/opt", "/bin", "/lib", "/lib64", "/sbin")
OPEN_SYSTEM = ("/var/tmp",)
SHARED_ROOTS = ("/home", "/tmp", "/var/tmp", "/mnt", "/media", "/srv")
HIDDEN_OK = (".worktrees",)
FILM_NAME = re.compile(r"\.film-[0-9a-f]{12}\.mp4")
KEPT_NAME = re.compile(r"[0-9]{8}-[0-9]{6}-[a-z0-9_-]{1,16}-[0-9a-f]{4}\.(?:png|mp4)")
KEPT_FILES = 40
KEPT_S = 7 * 86400
BUTTONS = ("left", "right", "middle")

FONTS = """<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<fontconfig><alias binding="same"><family>monospace</family><prefer>
<family>JetBrains Mono</family><family>JetBrainsMono Nerd Font</family><family>SF Mono</family><family>DejaVu Sans Mono</family>
<family>Noto Sans Mono</family><family>Liberation Mono</family></prefer></alias></fontconfig>
"""

APP_ENV = {
    "KUWAI_AGENT_DESKTOP": "1",
    "XDG_SESSION_TYPE": "wayland",
    "XDG_CURRENT_DESKTOP": "Hyprland",
    "ELECTRON_OZONE_PLATFORM_HINT": "wayland",
    "MOZ_ENABLE_WAYLAND": "1",
    "QT_QPA_PLATFORM": "wayland",
    "GDK_BACKEND": "wayland",
    "SDL_VIDEODRIVER": "wayland",
}

SAY = {
    "no_such_sandbox": "That desktop isn't running.",
    "sandbox_dead": "That desktop isn't running.",
    "not_ready": "That desktop is still starting.",
    "unqualified": "This computer can't run a private desktop.",
    "start_failed": "The desktop didn't start.",
    "no_such_program": "This desktop doesn't have that program. It has the system's programs and the shared folder.",
    "no_browser": "This desktop has no browser. One installed for the whole system would show up here.",
    "no_page": "No page is open. Give a url.",
    "bad_url": "Give a whole address that starts with http, https or file.",
    "page_failed": "The page didn't open.",
    "no_such_file": "That file isn't on this desktop.",
    "no_recorder": "Films need ffmpeg on this computer.",
    "filming": "A film is being made. Stop it first.",
    "not_filming": "No film was started.",
    "no_such_job": "No program with that name was started here.",
    "too_many_jobs": "Too many programs are running here. Stop one first.",
}


class DesktopError(Exception):
    def __init__(self, code, message, detail=""):
        super().__init__(message)
        self.code = code
        self.message = message
        self.detail = detail

    def result(self):
        error = {"code": self.code, "message": self.message}
        if self.detail:
            error["detail_untrusted"] = self.detail
        return {"ok": False, "error": error}


@contextlib.contextmanager
def plain_errors():
    try:
        yield
    except sbx.SandboxError as exc:
        raise DesktopError(exc.code, SAY.get(exc.code, exc.message), exc.message if exc.code in SAY else "") from exc


def runtime_dir(env):
    rt = env.get("XDG_RUNTIME_DIR")
    if not rt or not Path(rt).is_dir():
        raise DesktopError("unqualified", "There is no session to run a private desktop in.")
    return Path(rt)


def base_dir(env):
    base = Path(env.get("KUWAI_DESK_BASE") or runtime_dir(env) / "kad")
    base.mkdir(mode=0o700, parents=True, exist_ok=True)
    return base


def index_path(env):
    return runtime_dir(env) / "kuwai/agent-desktops.json"


def _json(path):
    try:
        doc = json.loads(Path(path).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return doc if isinstance(doc, dict) else {}


def _write_json(path, doc):
    tmp = path.with_name(f".{path.name}.{os.getpid()}.{secrets.token_hex(3)}")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as fp:
        json.dump(doc, fp)
    os.replace(tmp, path)


@contextlib.contextmanager
def _locked(base):
    with open(base / ".lock", "a", encoding="utf-8") as fp:
        fcntl.flock(fp, fcntl.LOCK_EX)
        yield


def keep(env, sid, kind, data):
    """A picture or film for the person, in the cache: only theirs to read, gone after a week."""
    folder = Path(env.get("XDG_CACHE_HOME") or Path(env.get("HOME") or Path.home()) / ".cache") / "kuwai/agent-desktops"
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    kept = sorted((p for p in folder.iterdir() if KEPT_NAME.fullmatch(p.name)), key=lambda p: p.name, reverse=True)
    for n, old in enumerate(kept):
        if n >= KEPT_FILES - 1 or time.time() - old.stat().st_mtime > KEPT_S:
            old.unlink(missing_ok=True)
    path = folder / f"{time.strftime('%Y%m%d-%H%M%S')}-{sid}-{secrets.token_hex(2)}.{kind}"
    with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as f:
        f.write(data)
    return path


def process_alive(rec):
    pid = rec.get("pid")
    return isinstance(pid, int) and rec.get("start") is not None and leftovers.start_ticks(pid) == rec.get("start")


def identity(pid=None):
    pid = pid or os.getpid()
    return {"pid": pid, "start": leftovers.start_ticks(pid)}


def _hash(key):
    return hashlib.sha256(str(key or "").encode()).hexdigest()


def live(base):
    """The desktops that are up, oldest first: (id, meta folder, state)."""
    out = []
    for entry in sorted(base.glob("*.d")):
        state = _json(entry / "state.json")
        if state.get("ready") and leftovers.owner_alive(entry):
            out.append((entry.name[:-2], entry, state))
    return sorted(out, key=lambda x: x[2].get("created_at", 0))


def held(meta):
    return process_alive(_json(meta / "hold.json"))


def memory(state):
    """What everything on a desktop uses together, and how many programs were ended because it was full."""
    try:
        group = Path(f"/proc/{int(state['pid'])}/cgroup").read_text().strip().rpartition("::")[2]
        if Path(group).name != state["unit"]:
            raise ValueError
        root = Path("/sys/fs/cgroup" + group)
        kept, events = (dict(line.split() for line in (root / f"memory.{name}").read_text().splitlines()) for name in ("stat", "events"))
        used = int((root / "memory.current").read_text()) - int(kept["inactive_file"])
        return {"mb": max(0, used) >> 20, "ended": int(events["oom_kill"])}
    except (OSError, ValueError, KeyError, TypeError):
        return {"mb": None, "ended": 0}


def generation(meta):
    return _json(meta / "generation").get("id", "")


def system_agents():
    """The agents a private desktop can open: it sees /usr and nothing of the owner's home."""
    from kuwai_agent_registry import AGENTS
    found = {}
    for agent in AGENTS:
        exe = next((p for p in (SYSTEM_BIN / cmd for cmd in agent["commands"]) if os.access(p, os.X_OK)), None)
        if exe:
            found[agent["id"]] = str(exe)
    return found


def refresh_index(env, failed=None):
    """What the shell shows: who has a desktop and since when, and why the last start failed. Never what is on it."""
    base = base_dir(env)
    path = index_path(env)
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with _locked(base):
        rows = [{"id": sid, "agent": st["owner"]["name"].removeprefix("agent:"), "folder": Path(st["folder"]).name if st.get("folder") else "",
                 "net": bool(st.get("net")), "tools": bool(st.get("tools")), "since": int(st.get("created_at", 0)), "w": st["w"], "h": st["h"]}
                for sid, _meta, st in live(base)]
        doc = {"v": 1, "desktops": rows, "startable": list(system_agents())}
        if failed:
            doc["failed"] = {"at": time.time(), "message": failed}
        _write_json(path, doc)
    return rows


def check_folder(raw, env):
    """The one folder a desktop may see: a real project folder, never a home, a system folder or a hidden one."""
    try:
        path = Path(str(raw)).expanduser().resolve(strict=True)
    except (OSError, RuntimeError):
        raise DesktopError("bad_folder", "That folder doesn't exist.")
    if not path.is_dir():
        raise DesktopError("bad_folder", "That isn't a folder.")
    home = Path(env.get("HOME") or Path.home()).resolve()
    if path == home or path in home.parents or str(path) in SHARED_ROOTS:
        raise DesktopError("bad_folder", "Choose one project folder, not your whole home.")
    if not any(Path(r) in path.parents for r in OPEN_SYSTEM) and any(path == Path(r) or Path(r) in path.parents for r in SYSTEM_ROOTS):
        raise DesktopError("bad_folder", "A system folder can't be shared with an agent's desktop.")
    if home in path.parents:
        parts = path.relative_to(home).parts
        for i, part in enumerate(parts):
            if part.startswith(".") and part not in HIDDEN_OK and "worktrees" not in parts[i + 1:-1]:
                raise DesktopError("bad_folder", "A hidden folder can hold keys and logins, so it can't be shared.")
    return path


def toolchains(env):
    """The person's own compilers and runtimes, which a desktop can be shown: only the folders with programs, never a settings folder."""
    home = Path(env.get("HOME") or Path.home())
    found = []

    def add(name, *folders, bins=()):
        real = [f.resolve() for f in folders if f.is_dir()]
        if real and all(f.stat().st_uid == os.getuid() for f in real):
            found.append({"name": name, "folders": [str(f) for f in real], "bins": [str(b.resolve()) for b in bins if b.is_dir()]})

    def newest(folder, pattern):
        def version(path):
            return [int(n) for n in re.findall(r"[0-9]+", str(path.relative_to(folder)))]
        return max(folder.glob(pattern), key=version, default=None) if folder.is_dir() else None

    fnm = home / ".local/share/fnm"
    node = next((n for n in (fnm / "aliases/default", newest(fnm / "node-versions", "*/installation"), newest(home / ".nvm/versions/node", "v*")) if n and (n / "bin/node").exists()), None)
    if node:
        add("Node", node / "bin", node / "lib", bins=[node / "bin"])
    add("Bun", home / ".bun/bin", bins=[home / ".bun/bin"])
    add("Deno", home / ".deno/bin", bins=[home / ".deno/bin"])
    rust = newest(home / ".rustup/toolchains", "stable-*") or newest(home / ".rustup/toolchains", "*")
    if rust:
        add("Rust", rust, bins=[rust / "bin"])
    add("Python", home / ".local/share/uv/python")
    add("test browsers", home / ".cache/ms-playwright")
    return found


def parse_size(spec):
    m = re.fullmatch(r"(\d{3,4})x(\d{3,4})", str(spec or DEFAULT_SIZE))
    if not m or not (640 <= int(m[1]) <= 1920 and 480 <= int(m[2]) <= 1200):
        raise DesktopError("bad_size", "Use a size from 640x480 to 1920x1200.")
    return int(m[1]), int(m[2])


def parse_idle(spec):
    with plain_errors():
        secs = sbx.parse_duration_s(spec, sbx.parse_duration_s(DEFAULT_IDLE, 0))
    if not IDLE_RANGE_S[0] <= secs <= IDLE_RANGE_S[1]:
        raise DesktopError("bad_idle", "Use an idle time from 1 minute to 2 hours.")
    return secs


def render_config(w, h):
    return "\n".join([
        "hl.config({",
        "    general = { gaps_in = 0, gaps_out = 0, border_size = 0 },",
        "    decoration = { rounding = 0, blur = { enabled = false }, shadow = { enabled = false } },",
        "    animations = { enabled = false },",
        "    misc = { vrr = 0, disable_hyprland_logo = true, disable_splash_rendering = true, disable_watchdog_warning = true },",
        "    ecosystem = { no_update_news = true, no_donation_nag = true },",
        "    xwayland = { enabled = false },",
        "})",
        'local function allow(b, t) pcall(hl.permission, { binary = b, type = t, mode = "allow" }) end',
        'allow("/usr/bin/grim", "screencopy")',
        'allow("/usr/bin/wtype", "input-capture")',
        'allow("/usr/bin/python3", "input-capture")',
        'allow("/usr/bin/python3", "cursorpos")',
        'hl.monitor({ output = "WAYLAND-1", disabled = true })',
        f'hl.monitor({{ output = "HEADLESS-1", mode = "{w}x{h}@{HZ}", position = "0x0", scale = 1 }})',
    ]) + "\n"


def start(env, agent, key, folder=None, write=False, net=False, size=None, idle=None, owner_pid=None, tools=False, tied=False):
    t0 = time.monotonic()
    env = dict(env)
    base = base_dir(env)
    share = check_folder(folder, env) if folder else None
    if write and share is None:
        raise DesktopError("bad_folder", "Name the folder this desktop may write to.")
    if net and not scope.supported():
        raise DesktopError("no_network", "This kernel can't give a private desktop the network safely. Start it without.")
    w, h = parse_size(size)
    idle_s = parse_idle(idle)
    env["KUWAI_SBX_BASE"] = str(base)
    with plain_errors():
        render = sbx.require_host(env, sbx.JAIL_BINARIES)
        with _locked(base):
            sbx.reap_dead_sandboxes(base)
            if sum(1 for d in base.glob("*.d") if leftovers.owner_alive(d)) >= MAX_DESKTOPS:
                raise DesktopError("too_many", f"{MAX_DESKTOPS} agents already have a desktop. Stop one first.")
            sid = sbx.allocate_id(base)
            rt_dir, meta = base / sid, base / f"{sid}.d"
            sbx.check_sun_path_budget(rt_dir)
            for folder_ in (rt_dir, meta):
                folder_.mkdir(mode=0o700)
                leftovers.claim(folder_)
        unit = f"kuwai-desk-{sid}.service"
        try:
            sbx.write_shims(meta / "shims")
            sbx.write_synthetic_passwd_group(meta)
            (meta / "sbx.lua").write_text(render_config(w, h), encoding="utf-8")
            (meta / "fonts.conf").write_text(FONTS, encoding="utf-8")
            now = time.time()
            _write_json(rt_dir / "boot.json", {
                "id": sid, "with_shell": False, "net": bool(net), "idle_ttl_s": idle_s, "hard_deadline": now + HARD_TTL_S,
                "monitors": [{"name": "HEADLESS-1", "w": w, "h": h, "hz": HZ, "scale": 1.0, "x": 0, "y": 0}]})
            binds = [("--ro-bind", p) for p in ("/opt", "/var/cache/fontconfig") if Path(p).is_dir()]
            if Path("/proc/keys").exists():
                binds.append(("--ro-bind", "/dev/null", "/proc/keys"))
            binds.append(("--ro-bind", meta / "fonts.conf", "/home/sbx/.config/fontconfig/fonts.conf"))
            app_env, kits = dict(APP_ENV), toolchains(env) if tools else []
            for kit in kits:
                binds += [("--ro-bind", f) for f in kit["folders"]]
                if kit["name"] == "test browsers":
                    app_env["PLAYWRIGHT_BROWSERS_PATH"] = kit["folders"][0]
            app_env["PATH"] = ":".join(["/run/sbx-bin", *(b for kit in kits for b in kit["bins"]), "/usr/bin", "/bin"])
            if share:
                binds.append(("--bind" if write else "--ro-bind", share))
            argv = sbx.build_bwrap_argv(
                sid=sid, worktree=None, rt_dir=rt_dir, meta_dir=meta, render_node_path=render["path"], allow_net=net, env=env,
                binds=binds, workdir=share, extra_env=app_env, home_bytes=HOME_BYTES, tmp_bytes=TMP_BYTES)
            _write_json(meta / "launch.json", {"worktree": str(share or ""), "bwrap_argv": argv})
            ready, pid, unit_used = sbx.boot_session(
                base, sid, unit, [sys.executable, str(ENTRY), "_run", sid], env, HARD_TTL_S + 60, limits=LIMITS,
                unit_props=("KeyringMode=private", "OOMPolicy=continue", f"ExecStopPost={sys.executable} {ENTRY} _index"),
                hint="kuwai sandbox doctor")
            _write_json(meta / "state.json", {
                "id": sid, "ready": True, "created_at": now, "expires_at": now + HARD_TTL_S, "idle_ttl_s": idle_s,
                "hypr_instance": ready["hypr_instance"], "wayland_display": ready["wayland_display"],
                "folder": str(share) if share else "", "write": bool(write), "net": bool(net), "w": w, "h": h,
                "tools": [kit["name"] for kit in kits], "tied": bool(tied), "grace_s": GRACE_S, "unit": unit_used, "pid": pid, "owner": {"name": str(agent), "key": _hash(key), **identity(owner_pid)}})
        except BaseException:
            sbx._force_stop(base, sid, unit if sbx._has_systemd_user() else None)
            refresh_index(env)
            raise
    refresh_index(env)
    return {"ok": True, "id": sid, "width": w, "height": h, "folder": str(share) if share else None, "can_write": bool(write),
            "network": bool(net), **({"tools": [kit["name"] for kit in kits]} if tools else {}), "stops_when_idle_s": idle_s, "ms": round((time.monotonic() - t0) * 1000)}


class Desktop:
    """One running desktop, opened as an agent (key), or as the person when no key is given."""

    def __init__(self, env, sid, key=None, agent=None):
        self.env = env
        base = base_dir(env)
        with plain_errors():
            self.meta, self.rt, self.state, self.ctl = sbx.load_live_sandbox(base, str(sid))
        self.sid = str(sid)
        self.w, self.h = self.state["w"], self.state["h"]
        self.authorize = None
        self.person = key is None
        if not self.person:
            self._claim(base, key, agent)

    def _claim(self, base, key, agent):
        owner = self.state["owner"]
        if secrets.compare_digest(owner["key"], _hash(key)):
            return
        if agent and owner["name"] == agent and not process_alive(owner):
            with _locked(base):
                now = _json(self.meta / "state.json")
                if now.get("owner") == owner:
                    now["owner"] = {"name": agent, "key": _hash(key), **identity()}
                    _write_json(self.meta / "state.json", now)
                    self.state = now
                    return
        raise DesktopError("not_yours", "That desktop belongs to another agent.")

    def _ask(self, payload, timeout=10.0):
        if not self.person and self.authorize:
            payload = dict(payload, expires_ms=self.authorize()["expires_ms"])
        if not self.person and held(self.meta):
            raise DesktopError("person_has_it", "The person has taken this desktop over. Wait for them to give it back.")
        marker = generation(self.meta) if not self.person else ""
        if not self.person and payload.get("op") == "run":
            payload = dict(payload, generation=marker)
        with plain_errors():
            reply = sbx.ctl_request(self.ctl, payload, timeout=timeout)
        if not self.person and payload.get("op") != "capture":
            if held(self.meta) or marker != generation(self.meta):
                raise DesktopError("person_has_it", "The person took over.")
            if self.authorize:
                self.authorize()
        if not isinstance(reply, dict) or not reply.get("ok"):
            reply = reply if isinstance(reply, dict) else {}
            code = str(reply.get("code", "failed"))
            raise DesktopError(code, SAY.get(code, "The desktop couldn't do that."),
                               sbx.cap_untrusted(reply.get("message", ""), 400) + ("\n" + str(reply["log_untrusted"]) if reply.get("log_untrusted") else ""))
        return reply

    def picture(self, fmt="png", passive=False, windows=False, crop=None):
        """The screen's bytes, and the open windows. Refused while the person holds it, even if they took it midway."""
        start = generation(self.meta)
        request = {"op": "capture", "format": fmt, "passive": passive, "layers": windows}
        if crop is not None:
            if not isinstance(crop, list) or len(crop) != 4 or not all(type(n) is int for n in crop):
                raise DesktopError("bad_crop", "Choose a rectangle inside the desktop.")
            x, y, width, height = crop
            if x < 0 or y < 0 or width <= 0 or height <= 0 or x + width > self.w or y + height > self.h:
                raise DesktopError("bad_crop", "Choose a rectangle inside the desktop.")
            request["crop"] = f"{width}x{height}+{x}+{y}"
        reply = self._ask(request)
        with plain_errors():
            data = sbx.take_jail_file(self.rt, str(reply.get("tmp_png", "")), sbx.CAPTURE_NAME_RE)
        if not self.person and (held(self.meta) or start != generation(self.meta)):
            raise DesktopError("person_has_it", "The person took over.")
        if not self.person and self.authorize:
            self.authorize()
        if not data.startswith(b"\x89PNG\r\n\x1a\n" if fmt == "png" else b"P6"):
            raise DesktopError("failed", "The desktop didn't return a picture.")
        rows = [{"app": c.get("class", ""), "title_untrusted": c.get("title_untrusted", c.get("title", "")), "at": c.get("at"), "size": c.get("size")}
                for c in reply.get("clients", []) if isinstance(c, dict)]
        return data, rows

    def do(self, actions):
        """Up to MAX_ACTIONS inputs in order; the first that fails stops the rest."""
        if not isinstance(actions, list) or not 1 <= len(actions) <= MAX_ACTIONS:
            raise DesktopError("bad_input", f"Send 1 to {MAX_ACTIONS} actions.")
        checked = [check_action(a, self.w, self.h) for a in actions]
        start = generation(self.meta)
        def check():
            if not self.person and (held(self.meta) or generation(self.meta) != start):
                raise DesktopError("person_has_it", "The person took over. Look again before continuing.")
        for n, act in enumerate(checked):
            try:
                if act["kind"] == "pause":
                    until = time.monotonic() + act["ms"] / 1000
                    while time.monotonic() < until:
                        check()
                        time.sleep(max(0, min(.04, until - time.monotonic())))
                    continue
                for _ in range(act.pop("count", 1)):
                    check()
                    self._ask({"op": "input", **act, **({} if self.person else {"generation": start})}, timeout=5.0 + len(act.get("text", "")) / 50 + act.get("ms", 0) / 1000)
            except DesktopError as exc:
                exc.detail = (exc.detail + f"\n{n} of {len(checked)} actions were done.").strip()
                raise
        return len(checked)

    def run(self, argv=None, wait_s=8.0, job=None, stop=False, cwd=None, limit=None):
        """Start a program, or hear from one that runs: its window or how it ended, and what it said since the last time."""
        if (argv is None) == (job is None) or job is not None and (not isinstance(job, str) or not re.fullmatch(r"j[0-9]{1,6}", job)) or type(stop) is not bool or stop and job is None:
            raise DesktopError("bad_command", "Send a command to start one, or the job to hear from or stop.")
        if argv is not None and (not isinstance(argv, list) or not 1 <= len(argv) <= 64 or not all(isinstance(a, str) and "\0" not in a for a in argv)):
            raise DesktopError("bad_command", "Send the command as a list: the program, then its arguments.")
        wait_s = min(30.0, max(0.0, float(wait_s)))
        lost = memory(self.state)["ended"]
        ask = {"job": job, "stop": stop} if job else {"argv": argv, "cwd": cwd}
        reply = self._ask({"op": "run", "timeout": wait_s, **ask, **({"limit": limit} if limit else {})}, timeout=wait_s + 10)
        window, code = reply.get("window"), reply.get("exit")
        out = {"ok": True, "job": reply["job"]}
        if window:
            out["window"] = {"app": str(window.get("class") or "")[:64], "title_untrusted": sbx.cap_untrusted(window.get("title") or ""), "at": window.get("at"), "size": window.get("size")}
        if code is not None:
            out["exit"] = code
        elif not window:
            out["running"] = True
        if reply.get("said_untrusted"):
            out["output_untrusted"] = reply["said_untrusted"]
        if reply.get("cut"):
            out["note"] = "Only the end of the output."
        if memory(self.state)["ended"] > lost:
            out["note"] = f"The desktop used up its {MEMORY_MB} MB and a program was ended."
        return out

    def follow(self, job, wait_s, limit, argv=None, cwd=None, stop=False):
        """For a shell that waits on a command: the next part of what it printed, and its end once all was read."""
        ask = {"job": job, "stop": stop} if job else {"argv": argv, "cwd": cwd, "whole": True}
        return self._ask({"op": "run", "timeout": wait_s, "limit": limit, **ask}, timeout=wait_s + 10)

    def film(self, stop=False):
        """Starts a film of the desktop, or ends it and returns where the person can find it."""
        reply = self._ask({"op": "film", "stop": stop, "generation": generation(self.meta)}, timeout=30.0)
        if not stop:
            return {"ok": True, "filming": True}
        with plain_errors():
            data = sbx.take_jail_file(self.rt, str(reply.get("film", "")), FILM_NAME)
        if data[4:8] != b"ftyp":
            raise DesktopError("failed", "The desktop didn't return a film.")
        return {"ok": True, "file": str(keep(self.env, self.sid, "mp4", data)), "seconds": reply.get("seconds"),
                **({"ended": reply["ended"]} if reply.get("ended") != "stopped" else {})}

    def take(self, pid=None):
        """Hold it for the person for as long as the viewer's process lives."""
        if not self.person:
            raise DesktopError("not_yours", "Only the person can take a desktop over.")
        _write_json(self.meta / "hold.json", {**identity(pid), "at": int(time.time())})
        token = {"id": secrets.token_hex(12)}
        _write_json(self.meta / "generation", token)
        _write_json(self.rt / "generation", token)

    def give(self):
        (self.meta / "hold.json").unlink(missing_ok=True)

    def stop(self):
        with plain_errors():
            sbx._force_stop(self.meta.parent, self.sid, self.state.get("unit"))
        refresh_index(self.env)


def _number(value, low, high):
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not low <= value <= high:
        raise DesktopError("bad_input", f"A number is missing or outside {low} to {high}.")
    return value


def check_action(a, w, h):
    if not isinstance(a, dict):
        raise DesktopError("bad_input", "Each action is an object with a type.")
    kind = a.get("type")

    def xy(kx, ky, required=True):
        if not required and a.get(kx) is None and a.get(ky) is None:
            return {}
        return {kx: _number(a.get(kx), 0, w - 1), ky: _number(a.get(ky), 0, h - 1)}

    button = a.get("button", "left")
    if button not in BUTTONS:
        raise DesktopError("bad_input", "The button is left, right or middle.")
    if kind == "click":
        return {"kind": "click", **xy("x", "y", False), "button": button, "count": int(_number(a.get("count", 1), 1, 3))}
    if kind == "move":
        return {"kind": "move", **xy("x", "y")}
    if kind == "drag":
        return {"kind": "drag", **xy("x1", "y1"), **xy("x2", "y2"), "button": button, "ms": int(_number(a.get("ms", 300), 50, MAX_PAUSE_MS))}
    if kind == "scroll":
        return {"kind": "scroll", **xy("x", "y", False), "dy": _number(a.get("dy", 0), -5000, 5000), "dx": _number(a.get("dx", 0), -5000, 5000)}
    if kind == "text":
        text = a.get("text")
        if not isinstance(text, str) or not 1 <= len(text) <= MAX_TEXT or "\0" in text:
            raise DesktopError("bad_input", f"Text is 1 to {MAX_TEXT} characters.")
        return {"kind": "text", "text": text}
    if kind == "key":
        chord = a.get("key")
        if not isinstance(chord, str) or not re.fullmatch(r"[A-Za-z0-9_+]{1,40}", chord):
            raise DesktopError("bad_input", "A key looks like Return or CTRL+L.")
        return {"kind": "key", "chord": chord, "via": "keyboard"}
    if kind == "wait":
        return {"kind": "pause", "ms": int(_number(a.get("ms", 500), 1, MAX_PAUSE_MS))}
    raise DesktopError("bad_input", "The type is click, move, drag, scroll, text, key or wait.")


class AgentSession:
    """What one agent's server process holds: its name, its key, and the desktops it started."""

    def __init__(self, env, agent):
        self.env = env
        self.agent = agent
        self.key = secrets.token_hex(16)

    def mine(self):
        return [sid for sid, _m, st in live(base_dir(self.env))
                if secrets.compare_digest(st["owner"]["key"], _hash(self.key))]

    def _orphans(self):
        return [sid for sid, _m, st in live(base_dir(self.env)) if st["owner"]["name"] == self.agent and not process_alive(st["owner"])]

    def open(self, sid=None):
        if sid is None:
            ids = self.mine() or self._orphans()
            if not ids:
                raise DesktopError("no_desktop", "You have no desktop. Start one first.")
            if len(ids) > 1:
                raise DesktopError("which", "You have more than one desktop: " + ", ".join(ids) + ". Name one.")
            sid = ids[0]
        return Desktop(self.env, sid, key=self.key, agent=self.agent)

    def start(self, another=False, **kw):
        have = self.mine()
        if have and not another:
            raise DesktopError("already", f"You already have desktop {have[0]}. Use it, stop it, or ask for another.")
        return start(self.env, self.agent, self.key, tied=True, **kw)

    def status(self):
        rows, others = [], 0
        for sid, meta, st in live(base_dir(self.env)):
            own = secrets.compare_digest(st["owner"]["key"], _hash(self.key))
            left = st["owner"]["name"] == self.agent and not process_alive(st["owner"])
            if not own and not left:
                others += 1
                continue
            rows.append({"id": sid, "width": st["w"], "height": st["h"], "folder": st.get("folder") or None, "can_write": bool(st.get("write")),
                         "network": bool(st.get("net")), "age_s": round(time.time() - st["created_at"]), "stops_when_idle_s": st["idle_ttl_s"],
                         "memory_mb": memory(st)["mb"], "memory_limit_mb": MEMORY_MB, **({"tools": st["tools"]} if st.get("tools") else {}), "person_has_it": held(meta), "left_by_earlier_session": left and not own})
        return {"ok": True, "desktops": rows, "other_agents_desktops": others, "limit": MAX_DESKTOPS}


def png_content(data):
    return {"type": "image", "data": base64.b64encode(data).decode("ascii"), "mimeType": "image/png"}


def selection(argv=("/usr/bin/wl-paste", "--primary", "--no-newline", "--type", "text")):
    """The owner's selected text, read once and never more than one byte past the limit."""
    data = b""
    try:
        with subprocess.Popen(argv, stdout=subprocess.PIPE, stdin=subprocess.DEVNULL, stderr=subprocess.DEVNULL) as proc:
            late = threading.Timer(2, proc.kill)
            late.start()
            try:
                data = proc.stdout.read(MAX_SELECTION + 1)
            finally:
                late.cancel()
                if len(data) > MAX_SELECTION:
                    proc.kill()
        text = data.decode()
        if proc.returncode == 0 and 0 < len(data) <= MAX_SELECTION and "\0" not in text:
            return text
    except (OSError, UnicodeError):
        pass
    raise DesktopError("no_selection", "Select up to 8 KB of plain text first.")


def start_agent(env, name, network):
    """A coding agent in a desktop of its own. It works by itself there, so only the longest idle time ends it."""
    try:
        exe = system_agents().get(name)
        if not exe:
            raise DesktopError("not_installed", "Install the system package for this agent first.")
        key = secrets.token_hex(16)
        info = start(env, name, key, net=network, idle=AGENT_IDLE)
        desk = Desktop(env, info["id"], key=key)
        try:
            if not desk.run(["kitty", "--config", "NONE", "--", exe], 10).get("window"):
                raise DesktopError("not_ready", "The agent didn’t open.")
        except BaseException:
            desk.stop()
            raise
    except DesktopError as exc:
        refresh_index(env, failed=exc.message)
        raise
    return info


def watch(env, sid, inp, outp):
    """The shell's viewer: a line for each new picture, and the person's take, give, input and stop on stdin."""
    leftovers.exit_cleanly_on_term()
    rt = runtime_dir(env) / "kuwai"
    leftovers.reap_dead(rt, VIEW_PREFIX)
    view = rt / f"{VIEW_PREFIX}{os.getpid()}"
    ended = threading.Event()
    wake = threading.Event()
    lock = threading.Lock()

    def say(doc):
        with lock:
            outp.write(json.dumps(doc) + "\n")
            outp.flush()

    desk = Desktop(env, sid)

    def listen():
        pending = None
        for line in inp:
            try:
                req = json.loads(line)
                op = req.get("op")
                if op == "take":
                    desk.take()
                    say({"type": "held", "held": True})
                elif op == "give":
                    desk.give()
                    say({"type": "held", "held": False})
                elif op == "preview" and req.get("id") == sid:
                    pending = None
                    text = selection()
                    pending = (text, time.monotonic() + 30)
                    say({"type": "selection", "chars": len(text)})
                elif op == "share" and req.get("id") == sid:
                    item, pending = pending, None
                    if not item or time.monotonic() >= item[1]:
                        raise DesktopError("expired", "Select the text again.")
                    desk._ask({"op": "selection", "text": item[0]})
                    say({"type": "shared", "chars": len(item[0])})
                elif op == "input" and held(desk.meta):
                    desk.do(req.get("actions"))
                elif op == "stop":
                    desk.stop()
            except DesktopError as exc:
                say({"type": "error", "message": exc.message})
            except (ValueError, AttributeError, OSError):
                continue
            wake.set()
        ended.set()
        wake.set()

    try:
        view.mkdir(mode=0o700, parents=True)
        leftovers.claim(view)
        threading.Thread(target=listen, daemon=True).start()
        last, n = "", 0
        while not ended.is_set():
            mine = held(desk.meta)
            try:
                data, _ = desk.picture("ppm", passive=not mine)
            except DesktopError:
                if not any(row[0] == desk.sid for row in live(desk.meta.parent)):
                    say({"type": "gone"})
                    return 0
                data = b""
            digest = hashlib.blake2b(data, digest_size=16).hexdigest() if data else last
            if digest != last:
                last, n = digest, n + 1
                path = view / f"{n % 3}.ppm"
                path.write_bytes(data)
                say({"type": "frame", "path": str(path), "n": n, "w": desk.w, "h": desk.h})
            wake.wait(HELD_EVERY_S if mine else WATCH_EVERY_S)
            wake.clear()
    except (leftovers.Terminated, BrokenPipeError, KeyboardInterrupt):
        pass
    finally:
        if _json(desk.meta / "hold.json").get("pid") == os.getpid():
            desk.give()
        shutil.rmtree(view, ignore_errors=True)
    return 0


def wait_for_end(rec, seconds=None):
    """Until this process ends, without polling; at once when it already has."""
    try:
        fd = os.pidfd_open(rec["pid"])
    except (OSError, KeyError, TypeError):
        return
    try:
        if process_alive(rec):
            select.select([fd], [], [], seconds)
    finally:
        os.close(fd)


def end_with_agent(meta, stop, tick=1.0):
    """A desktop goes a minute after the agent that asked for it, unless its next session picked it up or the person holds it."""
    while meta.is_dir():
        state = _json(meta / "state.json")
        if not state.get("ready"):
            time.sleep(tick)
            continue
        if not state.get("tied"):
            return
        wait_for_end(state["owner"])
        end = time.monotonic() + state.get("grace_s", GRACE_S)
        while time.monotonic() < end or held(meta):
            time.sleep(min(tick, .2 + max(0, end - time.monotonic())))
            if _json(meta / "state.json").get("owner") != state["owner"]:
                break
        else:
            return stop()


def _list_text(env):
    rows = live(base_dir(env))
    if not rows:
        return "No agent has a desktop open."
    lines = []
    for sid, meta, st in rows:
        extra = [st["folder"] and Path(st["folder"]).name + (" (can write)" if st.get("write") else " (read only)"),
                 "network" if st.get("net") else "", "you have it" if held(meta) else ""]
        minutes = int((time.time() - st["created_at"]) // 60)
        lines.append(f"{sid}  {st['owner']['name'].removeprefix('agent:')}  {minutes} min  " + "  ".join(x for x in extra if x))
    return "\n".join(lines)


def parser():
    p = argparse.ArgumentParser(prog="kuwai desktop", description="Private desktops for agents. They keep running while your screen is locked, and can't see or unlock it.")
    sub = p.add_subparsers(dest="cmd", metavar="COMMAND")
    c = sub.add_parser("list", help="who has a desktop open")
    c.add_argument("--json", action="store_true")
    c = sub.add_parser("view", help="look at one in the island")
    c.add_argument("id", nargs="?")
    c = sub.add_parser("stop", help="stop one, or all of them")
    c.add_argument("id", nargs="?")
    c.add_argument("--all", action="store_true")
    c = sub.add_parser("start", help="start one yourself; prints its id and the key that drives it")
    c.add_argument("--folder", help="the one folder it may read")
    c.add_argument("--write", action="store_true", help="let it write to that folder")
    c.add_argument("--network", action="store_true", help="let it use the network, this computer's local servers included")
    c.add_argument("--size", default=DEFAULT_SIZE)
    c.add_argument("--idle", default=DEFAULT_IDLE, help="stop after this long unused (20m)")
    c.add_argument("--name", default="you")
    from kuwai_agent_registry import AGENTS
    c = sub.add_parser("agent", help="open a system-installed coding agent in a fresh private desktop")
    c.add_argument("name", choices=[a["id"] for a in AGENTS])
    c.add_argument("--network", action="store_true")
    c = sub.add_parser("screenshot", help="save a picture of one")
    c.add_argument("id")
    c.add_argument("file")
    c = sub.add_parser("run", help="open an app in one: kuwai desktop run ID --key KEY -- kitty")
    c.add_argument("id")
    c.add_argument("--key", required=True)
    c.add_argument("argv", nargs="+")
    c = sub.add_parser("input", help='send input to one: kuwai desktop input ID --key KEY \'[{"type":"text","text":"hi"}]\'')
    c.add_argument("id")
    c.add_argument("--key", required=True)
    c.add_argument("actions")
    c = sub.add_parser("exec", help="from an agent's shell: run a command on the desktop that agent has, e.g. kuwai desktop exec -- npm run dev")
    c.add_argument("--id", help="which one, when the agent has several")
    c.add_argument("argv", nargs="+")
    c = sub.add_parser("_run")
    c.add_argument("id")
    sub.add_parser("_index")
    c = sub.add_parser("_watch")
    c.add_argument("id")
    return p


def command(args, env):
    if args.cmd in (None, "list"):
        if getattr(args, "json", False):
            print(json.dumps({"v": 1, "desktops": refresh_index(env)}))
        else:
            print(_list_text(env))
        return 0
    if args.cmd in ("_index", "_run") and env.get("KUWAI_SBX_BASE"):
        env = {**env, "KUWAI_DESK_BASE": env["KUWAI_SBX_BASE"]}
    if args.cmd == "_index":
        refresh_index(env)
        return 0
    if args.cmd == "_run":
        me = threading.main_thread()
        threading.Thread(target=end_with_agent, args=(base_dir(env) / f"{args.id}.d", lambda: signal.pthread_kill(me.ident, signal.SIGTERM)), daemon=True).start()
        try:
            return sbx._supervisor_main(args.id)
        finally:
            refresh_index(env)
    if args.cmd == "exec":
        from kuwai_desk_shell import execute
        return execute(live(base_dir(env)), args.argv, args.id)
    if args.cmd == "_watch":
        return watch(env, args.id, sys.stdin, sys.stdout)
    if args.cmd == "agent":
        print(json.dumps(start_agent(env, args.name, args.network)))
        return 0
    if args.cmd == "start":
        key = secrets.token_hex(16)
        got = start(env, "you" if args.name == "you" else args.name[:32], key, folder=args.folder, write=args.write, net=args.network, size=args.size, idle=args.idle)
        print(json.dumps({**got, "key": key}))
        return 0
    if args.cmd == "stop":
        ids = [s for s, _m, _st in live(base_dir(env))] if args.all else [args.id]
        if not args.all and not args.id:
            raise DesktopError("which", "Name the desktop to stop, or use --all.")
        for sid in ids:
            Desktop(env, sid).stop()
        print("Stopped." if ids else "No agent has a desktop open.")
        return 0
    if args.cmd == "view":
        r = subprocess.run([str(TOOL_ROOT / "bin/kuwai-ctl"), "ipc", "agentdesktops", "view", args.id or ""], capture_output=True, text=True)
        if r.returncode != 0:
            raise DesktopError("no_shell", "kuwai isn't running, so there is nowhere to show it.")
        return 0
    if args.cmd == "screenshot":
        data, _ = Desktop(env, args.id).picture(passive=True)
        Path(args.file).expanduser().write_bytes(data)
        print(Path(args.file).expanduser().resolve())
        return 0
    desk = Desktop(env, args.id, key=args.key)
    if args.cmd == "run":
        print(json.dumps(desk.run(args.argv)))
    else:
        try:
            actions = json.loads(args.actions)
        except ValueError:
            raise DesktopError("bad_input", "The actions aren't valid JSON.")
        print(json.dumps({"ok": True, "done": desk.do(actions)}))
    return 0


def main(argv=None):
    args = parser().parse_args(argv)
    try:
        return command(args, dict(os.environ)) or 0
    except DesktopError as exc:
        print(exc.message + (f"\n{exc.detail}" if exc.detail else ""), file=sys.stderr)
        return 1
