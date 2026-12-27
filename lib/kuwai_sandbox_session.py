"""Isolated headless Hyprland 0.57 + Quickshell session sandbox for kuwai.

Boots any kuwai worktree's real hypr/ and shell/ inside a bubblewrap namespace
with a private D-Bus session, fake home, short private XDG_RUNTIME_DIR, and an
Intel/non-NVIDIA DRM render node via lib/kuwai_wl_host.py. Never touches the
owner's live Hyprland compositor, live Quickshell, user/system bus, or dGPU.
"""
import argparse
import contextlib
import hashlib
import json
import os
import re
import secrets
import select
import shutil
import signal
import socket
import stat
import struct
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

TOOL_ROOT = Path(__file__).resolve().parents[1]
if str(TOOL_ROOT / "lib") not in sys.path:
    sys.path.insert(0, str(TOOL_ROOT / "lib"))

import kuwai_leftovers as leftovers  # noqa: E402
from kuwai_patience import patience  # noqa: E402
import kuwai_sandbox_reader as orca  # noqa: E402
import kuwai_scope as scope  # noqa: E402
import kuwai_vinput as vinput  # noqa: E402

BASE32_ALPHABET = "abcdefghijklmnopqrstuvwxyz234567"
ID_RE = re.compile(r"^[a-z0-9][a-z0-9_-]{0,15}$")
LIVE_MONITOR_RE = re.compile(r"^(?:eDP|DP|HDMI|DVI|VGA)-")
SUN_PATH_LIMIT = 107
HYPR_SIG_MAX = 62
HYPR_SOCK_SUFFIX = len("/hypr/") + HYPR_SIG_MAX + len("/.socket2.sock")
DEFAULT_MAX_SANDBOXES = 3
DEFAULT_IDLE_TTL_S = 10 * 60
SHELL_MALLOC_CONF = "narenas:2,tcache_max:4096,background_thread:true,dirty_decay_ms:1000,muzzy_decay_ms:0,thp:never"
SHELL_ENV_PREFIXES = ("QSG_", "QT_", "QML_", "QV4_")
DEFAULT_HARD_TTL_S = 2 * 3600
UNTRUSTED_CAP = 120
CAPTURE_NAME_RE = re.compile(r"\.cap-[0-9a-f]{12}\.(?:png|ppm)")
CAPTURE_MAX_BYTES = 256 * 1024 * 1024
APP_LOG_TAIL = 4000
REASON_READ_S = 0.4
SLOW_LIMITS = {"MemoryMax": "3G", "MemoryHigh": "2600M", "CPUQuota": "400%"}
SESSION_LIMITS = {"MemoryMax": "1536M", "MemoryHigh": "1200M", "CPUQuota": "200%", "CPUWeight": "20", "IOWeight": "20", "TasksMax": "512"}
RECORD_NAME_RE = re.compile(r"\.rec-[0-9a-f]{12}-\d{3}\.ppm")
RECORD_MAX_MS = 30000
RECORD_MAX_FRAMES = 1800
MAX_WAIT_TIMEOUT_S = 120.0
ACT_SUBCOMMANDS = ("state", "catalog", "plan", "check", "apply", "undo", "journal", "lease", "serve", "verbs")
DEFAULT_SETTLE_MS = 250
MIN_SETTLE_MS = 50
MAX_SETTLE_MS = 5000
MAX_CONCURRENT_CTL = 16

ERROR_PATTERNS = re.compile(
    r"TypeError:|ReferenceError:|SyntaxError:|Failed to load|caused by|Unable to assign|Binding loop detected"
)

ALLOWED_HYPR_QUERIES = {
    "monitors": {"optional_arg": {"all"}},
    "workspaces": {},
    "activeworkspace": {},
    "clients": {},
    "activewindow": {},
    "layers": {},
    "binds": {},
    "configerrors": {},
    "devices": {},
    "getoption": {"requires_arg": True},
    "cursorpos": {},
    "version": {},
    "rollinglog": {"raw_text": True},
    "globalshortcuts": {},
    "layouts": {},
    "workspacerules": {},
    "animations": {},
}

MONITOR_PRESETS = {
    "single": "1920x1080@60:1",
    "dual": "1920x1200@60:1.25,2560x1440@60:1",
}

MOD_BITS = {
    "SUPER": 64,
    "WIN": 64,
    "LOGO": 64,
    "MOD4": 64,
    "META": 64,
    "CTRL": 4,
    "CONTROL": 4,
    "ALT": 8,
    "MOD1": 8,
    "SHIFT": 1,
}

WTYPE_MODS = {
    "SUPER": "logo",
    "CTRL": "ctrl",
    "ALT": "alt",
    "SHIFT": "shift",
}

WTYPE_KEY_ALIASES = {
    "RETURN": "Return",
    "ENTER": "Return",
    "ESC": "Escape",
    "ESCAPE": "Escape",
    "TAB": "Tab",
    "SPACE": "space",
    "BACKSPACE": "BackSpace",
    "DELETE": "Delete",
    "UP": "Up",
    "DOWN": "Down",
    "LEFT": "Left",
    "RIGHT": "Right",
    "HOME": "Home",
    "END": "End",
    "PAGEUP": "Prior",
    "PAGEDOWN": "Next",
}

SYSTEMCTL_SHIM = """#!/usr/bin/env python3
import json, os, sys, time
log = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/run/k"), "blocked.jsonl")
try:
    with open(log, "a", encoding="utf-8") as fp:
        fp.write(json.dumps({"tool": os.path.basename(sys.argv[0]), "argv": sys.argv[1:], "at": round(time.time(), 3)}) + "\\n")
except OSError:
    pass
raise SystemExit(1)
"""

SYSTEMD_RUN_SHIM = """#!/usr/bin/env python3
import json, os, sys, time
args = sys.argv[1:]
log = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/run/k"), "blocked.jsonl")
if "--system" in args:
    try:
        with open(log, "a", encoding="utf-8") as fp:
            fp.write(json.dumps({"tool": "systemd-run", "argv": args, "at": round(time.time(), 3)}) + "\\n")
    except OSError:
        pass
    raise SystemExit(1)
if "--" in args:
    cmd = args[args.index("--") + 1:]
else:
    cmd = []
    i = 0
    takes_val = {"-p", "--property", "-u", "--unit", "--slice", "--description", "--setenv", "-E", "-d", "--working-directory", "--gid", "--uid"}
    while i < len(args):
        a = args[i]
        if a in takes_val:
            i += 2
            continue
        if a.startswith("-"):
            i += 1
            continue
        cmd = args[i:]
        break
if not cmd:
    try:
        with open(log, "a", encoding="utf-8") as fp:
            fp.write(json.dumps({"tool": "systemd-run", "argv": args, "at": round(time.time(), 3)}) + "\\n")
    except OSError:
        pass
    raise SystemExit(1)
os.execvp(cmd[0], cmd)
"""

DEFAULT_SETTINGS = {
    "bar": "island",
    "screensaverWhen": "off",
    "idleOwner": "shell",
    "idleDimAc": 0,
    "idleLockAc": 0,
    "idleOffAc": 0,
    "idleSleepAc": 0,
    "idleDimBattery": 0,
    "idleLockBattery": 0,
    "idleOffBattery": 0,
    "idleSleepBattery": 0,
    "updatesCheckHours": 0,
}


def shell_env_key(key):
    return key == "MALLOC_CONF" or (key.startswith(SHELL_ENV_PREFIXES) and key.replace("_", "").isalnum() and not key.endswith("PATH"))


def parse_shell_env(items):
    out = {}
    for item in items or ():
        key, sep, value = str(item).partition("=")
        if not sep or not shell_env_key(key):
            raise SandboxError("bad_shell_env", f"--shell-env takes MALLOC_CONF=… or a QSG_/QT_/QML_/QV4_ variable, not {key!r}", "", exit_code=64)
        out[key] = value
    return out


class SandboxError(Exception):
    def __init__(self, code, message, hint="", exit_code=1, extra=None):
        super().__init__(message)
        self.code = code
        self.message = message
        self.hint = hint
        self.exit_code = exit_code
        self.extra = extra or {}


def cap_untrusted(value, limit=UNTRUSTED_CAP):
    text = str(value or "")
    return text if len(text) <= limit else text[: limit - 1] + "…"


def translate_jail_runtime_path(rt_dir, jail_path):
    raw = str(jail_path or "")
    if not raw.startswith("/run/k/"):
        return ""
    rel = raw[len("/run/k/") :]
    if not rel or ".." in Path(rel).parts:
        return ""
    rt_real = Path(os.path.realpath(str(rt_dir)))
    candidate = rt_real / rel
    try:
        cand_real = Path(os.path.realpath(str(candidate)))
    except OSError:
        return ""
    if rt_real not in cand_real.parents:
        return ""
    return str(cand_real)


def parse_duration_s(spec, default_s):
    if spec is None or spec == "":
        return default_s
    m = re.fullmatch(r"\s*(\d+(?:\.\d+)?)\s*([smh]?)\s*", str(spec), re.I)
    if not m:
        raise SandboxError("bad_duration", f"invalid duration: {spec!r}", "use e.g. 300, 20m, or 2h", exit_code=64)
    val = float(m.group(1))
    unit = m.group(2).lower() or "s"
    mult = {"s": 1, "m": 60, "h": 3600}[unit]
    return max(1, int(round(val * mult)))


def validate_timeout(value, max_s=MAX_WAIT_TIMEOUT_S):
    t = float(value)
    if not (0.0 < t <= max_s):
        raise SandboxError(
            "bad_timeout",
            f"timeout must be > 0 and <= {max_s:g}s (got {value})",
            f"pass --timeout between 0.1 and {int(max_s)}",
            exit_code=64,
        )
    return t


def validate_settle_ms(value):
    ms = int(value)
    if ms < MIN_SETTLE_MS or ms > MAX_SETTLE_MS:
        raise SandboxError(
            "bad_settle_ms",
            f"--settle-ms must be between {MIN_SETTLE_MS} and {MAX_SETTLE_MS} (got {value})",
            f"pass --settle-ms between {MIN_SETTLE_MS} and {MAX_SETTLE_MS}",
            exit_code=64,
        )
    return ms


def _wait_geometry_signature(layers, clients, layer_ns=None, cls_name=None):
    if layer_ns:
        matched = [l for l in layers if l.get("namespace") == layer_ns and (l.get("w", 0) > 1 or l.get("h", 0) > 1)]
        return tuple(sorted((l.get("output", ""), l.get("namespace", ""), l.get("x", 0), l.get("y", 0), l.get("w", 0), l.get("h", 0)) for l in matched))
    if cls_name:
        matched = [
            c for c in clients
            if isinstance(c, dict) and (c.get("class") == cls_name or c.get("initialClass") == cls_name)
        ]
        return tuple(sorted((str(c.get("address", "")), tuple(c.get("at", ())), tuple(c.get("size", ()))) for c in matched))
    matched = [
        l for l in layers
        if str(l.get("namespace", "")).startswith("kuwai-") and (l.get("w", 0) > 1 or l.get("h", 0) > 1)
    ]
    return tuple(sorted((l.get("output", ""), l.get("namespace", ""), l.get("x", 0), l.get("y", 0), l.get("w", 0), l.get("h", 0)) for l in matched))


def _poll_until_settled(sample_fn, settle_ms, timeout_s, stop_check=None, poll_s=0.04, clock=time.monotonic, sleeper=time.sleep):
    t0 = clock()
    deadline = t0 + timeout_s
    settle_s = settle_ms / 1000.0
    last_sig = None
    stable_since = None
    while clock() < deadline:
        if stop_check and stop_check():
            return False, 0, round((clock() - t0) * 1000)
        sig = sample_fn()
        now = clock()
        if sig:
            if sig == last_sig and stable_since is not None:
                elapsed_stable = now - stable_since
                if elapsed_stable >= settle_s:
                    return True, round(elapsed_stable * 1000), round((now - t0) * 1000)
            else:
                last_sig = sig
                stable_since = now
        else:
            last_sig = None
            stable_since = None
        rem = deadline - clock()
        if rem <= 0:
            break
        sleeper(min(poll_s, rem))
    return False, 0, round((clock() - t0) * 1000)


def parse_monitors_spec(spec):
    raw = MONITOR_PRESETS.get((spec or "single").strip().lower(), (spec or "single").strip())
    if not raw:
        raise SandboxError("bad_monitor_spec", "empty monitor specification", "use e.g. single, dual, or 1920x1080@60:1", exit_code=64)
    monitors = []
    next_x = 0
    for idx, item in enumerate(raw.split(","), 1):
        part = item.strip()
        m = re.fullmatch(
            r"(?P<w>\d+)x(?P<h>\d+)(?:@(?P<at>\d+(?:\.\d+)?))?(?::(?P<scale>\d+(?:\.\d+)?))?(?:\+(?P<x>-?\d+)\+(?P<y>-?\d+))?",
            part,
        )
        if not m:
            raise SandboxError(
                "bad_monitor_spec",
                f"invalid monitor spec: {part!r}",
                "expected WxH[@HZ][:SCALE][+X+Y] (e.g. 2560x1440@60:1,1920x1080@60:1.25 or presets single/dual)",
                exit_code=64,
            )
        w = int(m.group("w"))
        h = int(m.group("h"))
        if w < 320 or h < 240 or w > 15360 or h > 8640:
            raise SandboxError("bad_monitor_spec", f"monitor size out of range: {w}x{h}", "use 320x240..15360x8640", exit_code=64)
        at_val = float(m.group("at")) if m.group("at") else None
        scale_val = float(m.group("scale")) if m.group("scale") else None
        if at_val is not None and scale_val is None and at_val <= 10.0:
            hz = 60
            scale = at_val
        else:
            hz = int(round(at_val)) if at_val is not None else 60
            scale = scale_val if scale_val is not None else 1.0
        if hz < 15 or hz > 480:
            raise SandboxError("bad_monitor_spec", f"refresh rate out of range: {hz}", "use 15..480 Hz", exit_code=64)
        if scale < 0.5 or scale > 6.0:
            raise SandboxError("bad_monitor_spec", f"scale out of range: {scale}", "use 0.5..6.0", exit_code=64)
        x = int(m.group("x")) if m.group("x") is not None else next_x
        y = int(m.group("y")) if m.group("y") is not None else 0
        monitors.append({"name": f"HEADLESS-{idx}", "w": w, "h": h, "hz": hz, "scale": scale, "x": x, "y": y})
        next_x = x + int(round(w / scale))
    return monitors


def sandbox_base_dir(env=None):
    env = os.environ if env is None else env
    override = env.get("KUWAI_SBX_BASE")
    if override:
        base = Path(override)
        base.mkdir(mode=0o700, parents=True, exist_ok=True)
        return base
    rt = env.get("XDG_RUNTIME_DIR")
    uid = os.getuid()
    if rt:
        rt_p = Path(rt)
        try:
            st = rt_p.stat()
            if stat.S_ISDIR(st.st_mode) and st.st_uid == uid and (st.st_mode & 0o077) == 0:
                base = rt_p / "ksb"
                base.mkdir(mode=0o700, parents=True, exist_ok=True)
                return base
        except OSError:
            pass
    default_run = Path(f"/run/user/{uid}")
    try:
        st = default_run.stat()
        if stat.S_ISDIR(st.st_mode) and st.st_uid == uid:
            base = default_run / "ksb"
            base.mkdir(mode=0o700, parents=True, exist_ok=True)
            return base
    except OSError:
        pass
    state_home = Path(env.get("XDG_STATE_HOME") or (Path.home() / ".local/state"))
    base = state_home / "kuwai/ksb"
    base.mkdir(mode=0o700, parents=True, exist_ok=True)
    return base


def cache_root(env=None):
    env = os.environ if env is None else env
    base = Path(env.get("XDG_CACHE_HOME") or (Path.home() / ".cache")) / "kuwai/sandbox"
    base.mkdir(mode=0o700, parents=True, exist_ok=True)
    return base


def check_sun_path_budget(rt_dir):
    worst = len(str(rt_dir)) + HYPR_SOCK_SUFFIX
    if worst >= SUN_PATH_LIMIT:
        raise SandboxError(
            "unqualified",
            f"sandbox runtime path too long for Unix sun_path ({worst} >= {SUN_PATH_LIMIT} bytes): {rt_dir}",
            "set XDG_RUNTIME_DIR or KUWAI_SBX_BASE to a shorter path (<= 24 chars)",
            exit_code=2,
            extra={"runtime_dir": str(rt_dir), "projected_bytes": worst, "limit_bytes": SUN_PATH_LIMIT},
        )


def validate_id(sid):
    if not sid or not ID_RE.fullmatch(sid):
        raise SandboxError(
            "no_such_sandbox",
            f"invalid sandbox id: {sid!r}",
            "run: kuwai-sandbox-session list",
        )
    return sid


def allocate_id(base, requested=None):
    if requested is not None:
        if not ID_RE.fullmatch(requested):
            raise SandboxError(
                "bad_id",
                f"invalid --id {requested!r}",
                "use 1-16 lowercase letters, digits, '-' or '_'",
                exit_code=64,
            )
        if (base / requested).exists() or (base / f"{requested}.d").exists():
            raise SandboxError(
                "id_in_use",
                f"sandbox id already exists: {requested}",
                f"stop it first with: kuwai-sandbox-session stop {requested}",
            )
        return requested
    for _ in range(64):
        cand = "".join(secrets.choice(BASE32_ALPHABET) for _ in range(4))
        if not (base / cand).exists() and not (base / f"{cand}.d").exists():
            return cand
    raise SandboxError("too_many_sandboxes", "failed to allocate a unique sandbox id", "stop unused sandboxes")


def _driver_of_render_node(node_path):
    name = Path(node_path).name
    uevent = Path("/sys/class/drm") / name / "device/uevent"
    try:
        for line in uevent.read_text(encoding="utf-8", errors="replace").splitlines():
            if line.startswith("DRIVER="):
                return line.split("=", 1)[1].strip()
    except OSError:
        pass
    return ""


def find_non_nvidia_render_node(dri_dir=Path("/dev/dri")):
    by_path = dri_dir / "by-path"
    candidates = []
    if by_path.is_dir():
        for link in sorted(by_path.glob("pci-*-render")):
            try:
                target = link.resolve(strict=True)
            except OSError:
                continue
            drv = _driver_of_render_node(target)
            if drv == "nvidia":
                continue
            prio = 0 if drv in ("i915", "xe", "amdgpu") else 1
            candidates.append((prio, link.name, str(target), drv or "unknown"))
    if not candidates and dri_dir.is_dir():
        for node in sorted(dri_dir.glob("renderD*")):
            drv = _driver_of_render_node(node)
            if drv == "nvidia":
                continue
            prio = 0 if drv in ("i915", "xe", "amdgpu") else 1
            candidates.append((prio, node.name, str(node), drv or "unknown"))
    if not candidates:
        return None
    candidates.sort()
    _, by_path_name, path, drv = candidates[0]
    return {"path": path, "by_path": by_path_name, "driver": drv}


def check_userns():
    bwrap = shutil.which("bwrap")
    if not bwrap:
        return False, "bwrap not found"
    try:
        r = subprocess.run(
            [bwrap, "--unshare-user", "--ro-bind", "/", "/", "--", "/usr/bin/true"],
            capture_output=True,
            text=True,
            timeout=5,
        )
        return r.returncode == 0, (r.stderr.strip() if r.returncode else "ok")
    except (OSError, subprocess.TimeoutExpired) as exc:
        return False, str(exc)


def check_fonts():
    fc = shutil.which("fc-match")
    if not fc:
        return {"ok": False, "missing": ["fontconfig"]}
    missing = []
    found = {}
    for fam in ("Phosphor", "Geist", "Inter"):
        try:
            r = subprocess.run([fc, "-f", "%{family}|%{file}", fam], capture_output=True, text=True, timeout=3)
            out = r.stdout.strip()
            resolved_fam, _, resolved_file = out.partition("|")
            if fam.lower() in resolved_fam.lower() or fam.lower() in resolved_file.lower():
                found[fam] = resolved_file
            else:
                missing.append(fam)
        except (OSError, subprocess.TimeoutExpired):
            missing.append(fam)
    return {"ok": "Phosphor" not in missing, "found": found, "missing": missing}


def run_doctor(env=None):
    env = os.environ if env is None else env
    base = sandbox_base_dir(env)
    sample_rt = base / "test"
    sun_bytes = len(str(sample_rt)) + HYPR_SOCK_SUFFIX
    userns_ok, userns_msg = check_userns()
    render = find_non_nvidia_render_node()
    fonts = check_fonts()
    checks = {
        "bwrap": {"ok": bool(shutil.which("bwrap")), "path": shutil.which("bwrap"), "pkg": "bubblewrap"},
        "userns": {"ok": userns_ok, "detail": userns_msg},
        "Hyprland": {"ok": bool(shutil.which("Hyprland")), "path": shutil.which("Hyprland"), "pkg": "hyprland"},
        "hyprctl": {"ok": bool(shutil.which("hyprctl")), "path": shutil.which("hyprctl"), "pkg": "hyprland"},
        "qs": {"ok": bool(shutil.which("qs")), "path": shutil.which("qs"), "pkg": "quickshell"},
        "grim": {"ok": bool(shutil.which("grim")), "path": shutil.which("grim"), "pkg": "grim"},
        "wtype": {"ok": bool(shutil.which("wtype")), "path": shutil.which("wtype"), "pkg": "wtype"},
        "dbus_daemon": {"ok": bool(shutil.which("dbus-daemon")), "path": shutil.which("dbus-daemon"), "pkg": "dbus"},
        "setpriv": {"ok": bool(shutil.which("setpriv")), "path": shutil.which("setpriv"), "pkg": "util-linux"},
        "pointer_helper": {"ok": (TOOL_ROOT / "lib/kuwai_vinput.py").is_file(), "path": str(TOOL_ROOT / "lib/kuwai_vinput.py")},
        "wl_host_helper": {"ok": (TOOL_ROOT / "lib/kuwai_wl_host.py").is_file(), "path": str(TOOL_ROOT / "lib/kuwai_wl_host.py")},
        "render_node": {"ok": render is not None, **(render or {})},
        "mesa_egl": {"ok": Path("/usr/share/glvnd/egl_vendor.d/50_mesa.json").is_file()},
        "sun_path": {"ok": sun_bytes < SUN_PATH_LIMIT, "base": str(base), "projected_bytes": sun_bytes, "limit": SUN_PATH_LIMIT},
        "fonts": fonts,
    }
    required = ("bwrap", "userns", "Hyprland", "hyprctl", "qs", "grim", "wtype", "dbus_daemon", "setpriv", "pointer_helper", "wl_host_helper", "render_node", "mesa_egl", "sun_path")
    missing = [k for k in required if not checks[k]["ok"]]
    return {
        "ok": len(missing) == 0,
        "cmd": "doctor",
        "qualified": len(missing) == 0,
        "missing": missing,
        "checks": checks,
        "note": "shell-auth/ and greeter/ are never started in a sandbox",
    }


def validate_worktree(path_str):
    wt = Path(path_str).expanduser().resolve()
    if not wt.is_dir():
        raise SandboxError("worktree_invalid", f"worktree does not exist: {wt}", "pass --worktree PATH to a kuwai checkout")
    if not (wt / "hypr/init.lua").is_file() or not (wt / "shell/shell.qml").is_file():
        raise SandboxError(
            "worktree_invalid",
            f"not a kuwai worktree (missing hypr/init.lua or shell/shell.qml): {wt}",
            "pass --worktree PATH pointing to a kuwai repository or worktree",
        )
    live_root = (Path.home() / "Projects/rice").resolve()
    return wt, wt == live_root


def seed_fake_home(home_dir, worktree, seed_name=None):
    for rel in (".config/hypr", ".config/kuwai", ".local/state/kuwai", ".local/share/fonts", ".cache/kuwai", ".cache/quickshell", ".cache/fontconfig"):
        (home_dir / rel).mkdir(parents=True, exist_ok=True)
    (home_dir / ".config/kuwai/settings.json").write_text(
        json.dumps(DEFAULT_SETTINGS, indent=2) + "\n", encoding="utf-8"
    )
    if seed_name:
        scenes_path = worktree / "tests/ui/scenes.json"
        if not scenes_path.is_file():
            raise SandboxError("seed_invalid", f"no scenes.json in {worktree}", "omit --seed or use a worktree with tests/ui/scenes.json")
        raw = json.loads(scenes_path.read_text(encoding="utf-8"))
        seeds = raw.get("seed", {}) if isinstance(raw, dict) else {}
        if seed_name == "default":
            selected = seeds
        elif seed_name in seeds:
            selected = {seed_name: seeds[seed_name]}
        else:
            raise SandboxError("seed_invalid", f"unknown seed: {seed_name}", f"available: default, {', '.join(sorted(seeds))}")
        home_real = home_dir.resolve()
        wt_real = worktree.resolve()
        for where, content in selected.items():
            target = (home_dir / where).resolve()
            if home_real not in target.parents:
                raise SandboxError("seed_invalid", f"seed escapes fake home: {where}", "fix seed path")
            target.parent.mkdir(parents=True, exist_ok=True)
            if isinstance(content, str) and content.startswith("copy:"):
                src = (worktree / content[5:]).resolve()
                if wt_real not in src.parents or not src.is_file():
                    raise SandboxError("seed_invalid", f"seed copies outside worktree: {content}", "fix seed source")
                shutil.copy2(src, target)
            else:
                target.write_text(json.dumps(content), encoding="utf-8")


def seed_locale_conf(home_dir, src):
    if not src.is_file() or src.stat().st_size > 4096:
        raise SandboxError("bad_locale_conf", f"--locale-conf takes a small regular file, not {src}", "", exit_code=64)
    (home_dir / ".config").mkdir(parents=True, exist_ok=True)
    (home_dir / ".config/locale.conf").write_text(src.read_text(encoding="utf-8", errors="replace"), encoding="utf-8")


LOCK_PASSWORD = "open"
LOCK_PASSWORD_SLOW = "slow"
PAM_LOGIN = "auth required pam_exec.so expose_authtok quiet /run/sbx-bin/lock-password\naccount required pam_permit.so\n"
PAM_CHECK = f"""#!/bin/sh
IFS= read -r word || :
[ "$word" = {LOCK_PASSWORD_SLOW} ] && sleep 4 && exit 0
[ "$word" = {LOCK_PASSWORD} ]
"""


def seed_lock_password(meta_dir):
    """What the sandbox's own lock screen takes: LOCK_PASSWORD at once, LOCK_PASSWORD_SLOW after a wait, nothing else. Its /etc only."""
    (meta_dir / "pam-login").write_text(PAM_LOGIN, encoding="utf-8")
    check = meta_dir / "shims" / "lock-password"
    check.write_text(PAM_CHECK, encoding="utf-8")
    check.chmod(0o755)


def write_shims(shims_dir):
    shims_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
    for name in ("systemctl", "loginctl"):
        p = shims_dir / name
        p.write_text(SYSTEMCTL_SHIM, encoding="utf-8")
        p.chmod(0o755)
    sr = shims_dir / "systemd-run"
    sr.write_text(SYSTEMD_RUN_SHIM, encoding="utf-8")
    sr.chmod(0o755)


def write_synthetic_passwd_group(meta_dir):
    uid, gid = os.getuid(), os.getgid()
    (meta_dir / "passwd").write_text(f"sbx:x:{uid}:{gid}:sandbox:/home/sbx:/bin/sh\n", encoding="utf-8")
    (meta_dir / "group").write_text(f"sbx:x:{gid}:\n", encoding="utf-8")


def render_bootstrap_lua(worktree, monitors, xwayland=False, film=False):
    wt_lua = json.dumps(str(worktree))
    startup_file = worktree / "hypr/kuwai/startup.lua"
    has_guard = startup_file.is_file() and "KUWAI_SANDBOX_SESSION" in startup_file.read_text(encoding="utf-8", errors="replace")
    lines = [
        'KUWAI_USER_DIR = "/home/sbx/.config/hypr"',
        f"KUWAI_ROOT = {wt_lua}",
        'package.path = KUWAI_ROOT .. "/hypr/?.lua;" .. package.path',
    ]
    if not has_guard:
        lines.append('package.loaded["kuwai.startup"] = {}')
    lines.extend([
        'local ok, err = pcall(dofile, KUWAI_ROOT .. "/hypr/init.lua")',
        'if not ok then print("[kuwai-sandbox] init error: " .. tostring(err)) end',
        "hl.config({",
        "    debug = { disable_logs = false },",
        "    misc = { vrr = 0, disable_hyprland_logo = true, disable_splash_rendering = true, disable_watchdog_warning = true },",
        f"    xwayland = {{ enabled = {'true' if xwayland else 'false'} }},",
        "})",
        'local function allow(b, t) pcall(hl.permission, { binary = b, type = t, mode = "allow" }) end',
        'allow("/usr/bin/grim", "screencopy")',
        'allow("/usr/bin/quickshell", "screencopy")',
        'allow("/usr/bin/quickshell", "cursorpos")',
        'allow("/usr/bin/wtype", "input-capture")',
        'allow("/usr/bin/python3", "input-capture")',
        'allow("/usr/bin/python3", "cursorpos")',
        'hl.monitor({ output = "WAYLAND-1", disabled = true })',
    ])
    if film:
        lines.append('allow("/usr/bin/python3[.0-9]*", "screencopy")')
    for m in monitors:
        lines.append(
            f'hl.monitor({{ output = {json.dumps(m["name"])}, mode = "{m["w"]}x{m["h"]}@{m["hz"]}", '
            f'position = "{m["x"]}x{m["y"]}", scale = {m["scale"]:g} }})'
        )
    return "\n".join(lines) + "\n"


def worktree_qml_cache_dir(worktree, env=None):
    digest = hashlib.sha256(str(worktree).encode("utf-8")).hexdigest()[:16]
    d = cache_root(env) / "qml" / digest
    d.mkdir(mode=0o700, parents=True, exist_ok=True)
    return d


def shell_command(worktree, runtime, home=Path("/home/sbx")):
    shell = worktree / "shell"
    launcher = shell / "qml-cache.sh"
    qs = ["/usr/bin/qs", "-p", str(shell)]
    if not launcher.is_file():
        return qs
    return ["sh", str(launcher), str(shell), str(Path(runtime) / "kuwai/qml"), str(home / ".cache/quickshell/kuwai"), *qs]


def fontconfig_cache_dir(env=None):
    d = cache_root(env) / "fontconfig"
    d.mkdir(mode=0o700, parents=True, exist_ok=True)
    return d


def mesa_cache_dir(env=None):
    d = cache_root(env) / "mesa"
    d.mkdir(mode=0o700, parents=True, exist_ok=True)
    return d


def prune_caches(env=None):
    root = cache_root(env)
    qml_base = root / "qml"
    if qml_base.is_dir():
        entries = sorted((p for p in qml_base.iterdir() if p.is_dir()), key=lambda p: p.stat().st_mtime, reverse=True)
        for old in entries[12:]:
            shutil.rmtree(old, ignore_errors=True)
    cap_base = root / "captures"
    if cap_base.is_dir():
        now = time.time()
        entries = sorted((p for p in cap_base.iterdir() if p.is_dir()), key=lambda p: p.stat().st_mtime, reverse=True)
        for idx, old in enumerate(entries):
            if idx >= 20 or (now - old.stat().st_mtime) > 7 * 86400:
                shutil.rmtree(old, ignore_errors=True)


def opt_binds(names, root=Path("/opt")):
    binds = []
    for name in names or ():
        folder = root / name
        if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._ -]*", name) or folder.is_symlink() or not folder.is_dir():
            raise SandboxError("bad_opt", f"no application folder {name!r} in {root}", f"--opt takes a folder name in {root}", exit_code=64)
        binds.append(("--ro-bind", folder))
    return binds


def build_bwrap_argv(
    sid,
    worktree,
    rt_dir,
    meta_dir,
    render_node_path,
    allow_net=False,
    env=None,
    qml_cache=None,
    fc_cache=None,
    mesa_cache=None,
    user_fonts=None,
    inner_cmd=None,
    lang="C.UTF-8",
    binds=(),
    workdir=None,
    extra_env=None,
    home_bytes=0,
    tmp_bytes=0,
):
    env = os.environ if env is None else env
    home = "/home/sbx"
    cmd = ["bwrap", "--unshare-all"]
    if allow_net:
        cmd.append("--share-net")
    cmd.extend([
        "--die-with-parent",
        "--new-session",
        "--clearenv",
        "--ro-bind", "/usr", "/usr",
        "--symlink", "usr/bin", "/bin",
        "--symlink", "usr/lib", "/lib",
        "--symlink", "usr/lib", "/lib64",
        "--dir", "/etc",
        "--ro-bind", "/etc/fonts", "/etc/fonts",
        "--ro-bind", "/etc/ld.so.cache", "/etc/ld.so.cache",
    ])
    if Path("/etc/localtime").exists():
        cmd.extend(["--ro-bind", "/etc/localtime", "/etc/localtime"])
    cmd.extend([
        "--ro-bind", str(meta_dir / "passwd"), "/etc/passwd",
        "--ro-bind", str(meta_dir / "group"), "/etc/group",
        "--dir", "/etc/dbus-1",
    ])
    if (meta_dir / "pam-login").is_file():
        cmd.extend(["--dir", "/etc/pam.d", "--ro-bind", str(meta_dir / "pam-login"), "/etc/pam.d/login"])
    if allow_net and Path("/etc/resolv.conf").exists():
        cmd.extend(["--ro-bind", "/etc/resolv.conf", "/etc/resolv.conf"])
    for net_file in ("/etc/ssl", "/etc/ca-certificates", "/etc/hosts") if allow_net else ():
        if Path(net_file).exists():
            cmd.extend(["--ro-bind", net_file, net_file])
    cmd.extend([
        "--ro-bind", "/sys", "/sys",
        "--proc", "/proc",
        "--dev", "/dev",
        "--dev-bind", str(render_node_path), "/dev/dri/renderD128",
        *(["--size", str(tmp_bytes)] if tmp_bytes else []),
        "--tmpfs", "/tmp",
        "--tmpfs", "/run",
        "--bind", str(rt_dir), "/run/k",
        "--dir", "/home",
        *(["--size", str(home_bytes), "--tmpfs", home] if home_bytes else ["--bind", str(meta_dir / "home"), home]),
    ])
    if worktree is not None:
        cmd.extend(["--ro-bind", str(worktree), str(worktree)])
    for kind, src, *dest in binds:
        cmd.extend([kind, str(src), str(dest[0] if dest else src)])
    cmd.extend([
        "--ro-bind", str(TOOL_ROOT / "lib"), "/run/sbx-lib",
        "--ro-bind", str(meta_dir / "shims"), "/run/sbx-bin",
        "--ro-bind", str(meta_dir / "sbx.lua"), "/run/sbx.lua",
    ])
    fonts_dir = Path(user_fonts) if user_fonts is not None else (Path.home() / ".local/share/fonts")
    if fonts_dir.is_dir():
        cmd.extend(["--ro-bind", str(fonts_dir), "/home/sbx/.local/share/fonts"])
    if qml_cache is not None:
        cmd.extend(["--bind", str(qml_cache), "/home/sbx/.cache/quickshell"])
    if fc_cache is not None:
        cmd.extend(["--bind", str(fc_cache), "/home/sbx/.cache/fontconfig"])
    if mesa_cache is not None:
        cmd.extend(["--bind", str(mesa_cache), "/home/sbx/.cache/mesa_shader_cache"])
    cmd.extend(["--chdir", str(workdir or worktree or home)])

    sbx_env = {
        "PATH": "/run/sbx-bin:/usr/bin:/bin",
        "HOME": "/home/sbx",
        "XDG_CONFIG_HOME": "/home/sbx/.config",
        "XDG_STATE_HOME": "/home/sbx/.local/state",
        "XDG_DATA_HOME": "/home/sbx/.local/share",
        "XDG_CACHE_HOME": "/home/sbx/.cache",
        "XDG_RUNTIME_DIR": "/run/k",
        "KUWAI_SANDBOX_SESSION": sid,
        "OLLAMA_HOST": "http://127.0.0.1:11434",
        "KUWAI_GPU": "intel",
        "AQ_BACKENDS": "headless",
        "AQ_NO_MODIFIERS": "1",
        "HYPRLAND_NO_SD_NOTIFY": "1",
        "HYPRLAND_NO_SD_VARS": "1",
        "HYPRLAND_NO_CRASHREPORTER": "1",
        "__EGL_VENDOR_LIBRARY_FILENAMES": "/usr/share/glvnd/egl_vendor.d/50_mesa.json",
        "__GLX_VENDOR_LIBRARY_NAME": "mesa",
    }
    if worktree is not None:
        sbx_env["KUWAI_ROOT"] = str(worktree)
    sbx_env.update(extra_env or {})
    if lang:
        sbx_env["LANG"] = lang
    if Path("/usr/share/vulkan/icd.d/intel_icd.json").is_file():
        sbx_env["VK_ICD_FILENAMES"] = "/usr/share/vulkan/icd.d/intel_icd.json"
    for k, v in sbx_env.items():
        cmd.extend(["--setenv", k, v])

    if inner_cmd:
        cmd.extend(inner_cmd)
    else:
        cmd.extend(["/usr/bin/python3", "/run/sbx-lib/kuwai_sandbox_session.py", "_inner", sid, str(worktree or home)])
    return cmd


def verify_sandbox_socket(rt_dir, sock_path):
    rt_real = Path(os.path.realpath(str(rt_dir)))
    sock_p = Path(sock_path)
    try:
        lst = os.lstat(str(sock_p))
    except OSError as exc:
        raise SandboxError(
            "not_a_sandbox_socket",
            f"sandbox socket missing: {sock_p} ({exc})",
            "check: kuwai-sandbox-session list",
        )
    if stat.S_ISLNK(lst.st_mode):
        raise SandboxError(
            "not_a_sandbox_socket",
            f"refusing symlinked socket: {sock_p}",
            "sandbox sockets must never be symlinks",
        )
    sock_real = Path(os.path.realpath(str(sock_p)))
    if rt_real not in sock_real.parents:
        raise SandboxError(
            "not_a_sandbox_socket",
            f"socket {sock_real} escapes sandbox runtime dir {rt_real}",
            "refusing to connect outside sandbox",
        )
    if not stat.S_ISSOCK(lst.st_mode):
        raise SandboxError(
            "not_a_sandbox_socket",
            f"path is not a Unix socket: {sock_real}",
            "check: kuwai-sandbox-session list",
        )
    if lst.st_uid != os.getuid():
        raise SandboxError(
            "not_a_sandbox_socket",
            f"socket owned by uid {lst.st_uid}, expected {os.getuid()}",
            "refusing socket owned by another user",
        )
    return sock_real


def verify_sandbox_owner(meta_dir, rt_dir):
    uid = os.getuid()
    for d in (meta_dir, rt_dir):
        try:
            st = os.lstat(str(d))
        except OSError:
            raise SandboxError("no_such_sandbox", f"sandbox folder missing: {d}", "run: kuwai-sandbox-session list")
        if stat.S_ISLNK(st.st_mode) or not stat.S_ISDIR(st.st_mode):
            raise SandboxError("not_a_sandbox_socket", f"sandbox path is not a directory: {d}", "refusing unsafe sandbox dir")
        if st.st_uid != uid:
            raise SandboxError("not_a_sandbox_socket", f"sandbox dir owned by uid {st.st_uid}", "refusing foreign sandbox")


def reap_dead_sandboxes(base):
    gone = []
    if not base.is_dir():
        return gone
    for entry in sorted(base.iterdir()):
        sid = entry.name[:-2] if entry.name.endswith(".d") else entry.name
        if not ID_RE.fullmatch(sid) or not entry.is_dir() or entry.is_symlink():
            continue
        try:
            if entry.stat().st_uid != os.getuid():
                continue
        except OSError:
            continue
        meta = base / f"{sid}.d"
        alive = leftovers.owner_alive(meta) if meta.is_dir() else leftovers.owner_alive(entry)
        if alive is False:
            shutil.rmtree(entry, ignore_errors=True)
            gone.append(str(entry))
    return gone


def list_sandboxes(base, reap=True):
    if reap:
        reap_dead_sandboxes(base)
    items = []
    if not base.is_dir():
        return items
    now = time.time()
    for entry in sorted(base.iterdir()):
        if not entry.name.endswith(".d") or not entry.is_dir() or entry.is_symlink():
            continue
        sid = entry.name[:-2]
        state_file = entry / "state.json"
        if not state_file.is_file():
            continue
        try:
            st = json.loads(state_file.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            continue
        alive = bool(leftovers.owner_alive(entry))
        act_file = base / sid / "last_activity"
        try:
            last_act = float(act_file.read_text().strip()) if act_file.is_file() else float(st.get("created_at", now))
        except (OSError, ValueError):
            last_act = float(st.get("created_at", now))
        items.append({
            "id": sid,
            "worktree": st.get("worktree", ""),
            "age_s": round(max(0.0, now - float(st.get("created_at", now))), 1),
            "idle_s": round(max(0.0, now - last_act), 1),
            "alive": alive,
            "ready": bool(st.get("ready", False)),
            "outputs": st.get("outputs", []),
            "net": bool(st.get("net", False)),
            "unit": st.get("unit"),
            "expires_at": st.get("expires_at"),
        })
    return items


def load_live_sandbox(base, sid):
    validate_id(sid)
    reap_dead_sandboxes(base)
    meta_dir = base / f"{sid}.d"
    rt_dir = base / sid
    if not meta_dir.exists() and not rt_dir.exists():
        raise SandboxError("no_such_sandbox", f"no sandbox with id {sid}", "run: kuwai-sandbox-session list")
    verify_sandbox_owner(meta_dir, rt_dir)
    if not leftovers.owner_alive(meta_dir):
        raise SandboxError("sandbox_dead", f"sandbox {sid} is no longer running", "run: kuwai-sandbox-session list")
    state_file = meta_dir / "state.json"
    if not state_file.is_file():
        raise SandboxError("not_ready", f"sandbox {sid} has no state yet", f"kuwai-sandbox-session wait {sid} --log 'Configuration Loaded' --timeout 10")
    try:
        state = json.loads(state_file.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        raise SandboxError("not_ready", f"cannot read sandbox state: {exc}", f"kuwai-sandbox-session stop {sid}")
    ctl_sock = verify_sandbox_socket(rt_dir, rt_dir / "ctl.sock")
    wd = state.get("wayland_display")
    if wd:
        verify_sandbox_socket(rt_dir, rt_dir / wd)
    sig = state.get("hypr_instance")
    if sig:
        verify_sandbox_socket(rt_dir, rt_dir / "hypr" / sig / ".socket.sock")
    return meta_dir, rt_dir, state, ctl_sock


def ctl_request(ctl_sock, payload, timeout=15.0):
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    sock.settimeout(timeout)
    try:
        sock.connect(str(ctl_sock))
        sock.sendall((json.dumps(payload) + "\n").encode("utf-8"))
        sock.shutdown(socket.SHUT_WR)
        chunks = []
        while True:
            data = sock.recv(65536)
            if not data:
                break
            chunks.append(data)
    except socket.timeout:
        raise SandboxError("timeout", f"sandbox control request timed out after {timeout:g}s", "check: kuwai-sandbox-session logs <id>")
    except OSError as exc:
        raise SandboxError("sandbox_dead", f"failed to reach sandbox control socket: {exc}", "check: kuwai-sandbox-session list")
    finally:
        sock.close()
    raw = b"".join(chunks).decode("utf-8", errors="replace").strip()
    if not raw:
        raise SandboxError("sandbox_dead", "empty reply from sandbox control socket", "check: kuwai-sandbox-session list")
    try:
        return json.loads(raw)
    except ValueError as exc:
        raise SandboxError("internal_error", f"invalid JSON from sandbox: {exc}", "")


def _parse_key_chord(chord):
    mods = 0
    mod_names = []
    key = ""
    for raw in str(chord or "").split("+"):
        tok = raw.strip()
        if not tok:
            continue
        up = tok.upper()
        if up in MOD_BITS:
            bit = MOD_BITS[up]
            if not (mods & bit):
                mods |= bit
                canon = {64: "SUPER", 4: "CTRL", 8: "ALT", 1: "SHIFT"}[bit]
                mod_names.append(canon)
        else:
            key = tok
    if not key:
        raise SandboxError("bad_input", f"missing key in chord: {chord!r}", "use e.g. SUPER+T or Return", exit_code=64)
    order = ("SUPER", "CTRL", "ALT", "SHIFT")
    ordered_mods = [m for m in order if m in mod_names]
    canon_chord = "+".join(ordered_mods + [key.upper()])
    return mods, ordered_mods, key, canon_chord


def _validate_hypr_query(query, arg=None):
    spec = ALLOWED_HYPR_QUERIES.get(query)
    if spec is None:
        raise SandboxError(
            "hypr_query_not_allowed",
            f"hypr query not allowed: {query!r}",
            f"allowed: {', '.join(sorted(ALLOWED_HYPR_QUERIES))}",
        )
    if spec.get("requires_arg"):
        if not arg or not re.fullmatch(r"[A-Za-z0-9_:.-]+", arg):
            raise SandboxError("hypr_query_not_allowed", f"{query} requires a valid option name", "e.g. hypr <id> getoption general:border_size", exit_code=64)
        return [query, arg], spec
    if arg is not None:
        opt = spec.get("optional_arg", set())
        if arg not in opt:
            raise SandboxError("hypr_query_not_allowed", f"argument {arg!r} not allowed for {query}", f"allowed args: {', '.join(sorted(opt)) or 'none'}", exit_code=64)
        return [query, arg], spec
    return [query], spec


def _sanitize_clients(clients):
    out = []
    for c in clients if isinstance(clients, list) else []:
        if not isinstance(c, dict):
            continue
        item = dict(c)
        item["title_untrusted"] = cap_untrusted(item.pop("title", ""))
        if "initialTitle" in item:
            item["initialTitle_untrusted"] = cap_untrusted(item.pop("initialTitle", ""))
        out.append(item)
    return out


def _sanitize_hypr_result(query, data):
    if query == "clients" and isinstance(data, list):
        return _sanitize_clients(data)
    if query == "activewindow" and isinstance(data, dict):
        item = dict(data)
        if "title" in item:
            item["title_untrusted"] = cap_untrusted(item.pop("title", ""))
        if "initialTitle" in item:
            item["initialTitle_untrusted"] = cap_untrusted(item.pop("initialTitle", ""))
        return item
    return data


def _inner_env(sig, wd):
    env = dict(os.environ)
    env["XDG_RUNTIME_DIR"] = "/run/k"
    env["DBUS_SESSION_BUS_ADDRESS"] = "unix:path=/run/k/bus"
    env["HYPRLAND_INSTANCE_SIGNATURE"] = sig
    env["WAYLAND_DISPLAY"] = f"/run/k/{wd}"
    return env


def _run_hyprctl(env, args, json_mode=True, timeout=3.0):
    cmd = ["/usr/bin/hyprctl"]
    if json_mode:
        cmd.append("-j")
    cmd.extend(args)
    r = subprocess.run(cmd, env=env, capture_output=True, text=True, timeout=timeout)
    return r


@contextlib.contextmanager
def _own_capture(env, seconds=5):
    slot = "shot" if seconds <= 10 else "scroll"

    def hold(on):
        with contextlib.suppress(OSError, subprocess.TimeoutExpired):
            _run_hyprctl(env, ["eval", f'if kuwai and kuwai.capture_hold then kuwai.capture_hold({on}, "{slot}", {seconds}) end'], json_mode=False, timeout=1.5)

    hold("true")
    try:
        yield
    finally:
        hold("false")


def _verify_inner_compositor(env, expected_sig):
    if env.get("HYPRLAND_INSTANCE_SIGNATURE") != expected_sig:
        return False, "instance signature mismatch"
    try:
        r = _run_hyprctl(env, ["monitors"], json_mode=True, timeout=2.5)
        if r.returncode != 0:
            return False, f"hyprctl monitors failed: {r.stderr.strip()}"
        mons = json.loads(r.stdout)
    except (OSError, ValueError, subprocess.TimeoutExpired) as exc:
        return False, str(exc)
    for m in mons if isinstance(mons, list) else []:
        name = str(m.get("name", ""))
        if LIVE_MONITOR_RE.match(name):
            return False, f"refusing physical output {name}"
    return True, mons


def _monitor_bbox(mons):
    usable = [m for m in mons if not m.get("disabled") and m.get("width", 0) > 0 and m.get("height", 0) > 0]
    if not usable:
        return 0, 0, 1920, 1080
    min_x = min(float(m.get("x", 0)) for m in usable)
    min_y = min(float(m.get("y", 0)) for m in usable)
    max_x = max(float(m.get("x", 0)) + _logical_span(m, "width") for m in usable)
    max_y = max(float(m.get("y", 0)) + _logical_span(m, "height") for m in usable)
    return min_x, min_y, max(1.0, max_x - min_x), max(1.0, max_y - min_y)


def _logical_span(mon, key):
    span = float(mon.get(key, 0)) / max(0.25, float(mon.get("scale", 1)))
    if int(mon.get("transform", 0)) % 2:
        span = float(mon.get("height" if key == "width" else "width", 0)) / max(0.25, float(mon.get("scale", 1)))
    return span


POINTER_PROBE_RECT = (120, 200, 240, 160)
POINTER_PROBE_TARGETS = ((12, 9), (120, 80), (227, 151), (61, 133))
POINTER_TOLERANCE_PX = 2.0


class _ProbeReader:
    def __init__(self, proc):
        self.proc = proc
        self.buf = b""
        self.events = []

    def pump(self, wait_s):
        deadline = time.monotonic() + wait_s
        fd = self.proc.stdout.fileno()
        while True:
            left = deadline - time.monotonic()
            if left <= 0:
                return
            ready, _, _ = select.select([fd], [], [], left)
            if not ready:
                return
            chunk = os.read(fd, 65536)
            if not chunk:
                return
            self.buf += chunk
            while b"\n" in self.buf:
                line, self.buf = self.buf.split(b"\n", 1)
                try:
                    self.events.append(json.loads(line.decode("utf-8", "replace")))
                except ValueError:
                    continue

    def wait_for(self, kinds, wait_s):
        deadline = time.monotonic() + wait_s
        start = len(self.events)
        while time.monotonic() < deadline:
            if any(e.get("ev") in kinds for e in self.events[start:]):
                return True
            self.pump(min(0.05, max(0.0, deadline - time.monotonic())))
        return any(e.get("ev") in kinds for e in self.events[start:])

    def believed(self):
        pos = None
        for e in self.events:
            if e.get("ev") in ("enter", "motion"):
                pos = (float(e["x"]), float(e["y"]))
            elif e.get("ev") == "leave" or (e.get("ev") == "seat" and not e.get("pointer")):
                pos = None
        return pos

    def press_at(self, since):
        pos = None
        for i, e in enumerate(self.events):
            kind = e.get("ev")
            if kind in ("enter", "motion"):
                pos = (float(e["x"]), float(e["y"]))
            elif kind == "leave" or (kind == "seat" and not e.get("pointer")):
                pos = None
            elif kind == "button" and e.get("pressed") and i >= since:
                return pos
        return "no-press"


def _pointer_err(seen, want):
    if seen is None or seen == "no-press":
        return None
    return round(max(abs(seen[0] - want[0]), abs(seen[1] - want[1])), 3)


def pointer_selftest(env, wayland_socket, mons, seat_pointer, only_output=None, tolerance=POINTER_TOLERANCE_PX):
    """Drive the seat pointer onto a known-position probe surface on each output.

    The probe (lib/kuwai_probe_surface.py) reports what its client receives,
    surface-local, so this measures the whole path a shell surface depends on:
    the absolute mapping, Hyprland's hit test and the wl_pointer enter/motion a
    client sees, including the first entry and a click with no move before it.
    """
    min_x, min_y, bbox_w, bbox_h = _monitor_bbox(mons)
    px, py, pw, ph = POINTER_PROBE_RECT
    results = []
    worst = 0.0
    ok = True
    for mon in mons:
        if mon.get("disabled") or (only_output and mon.get("name") != only_output):
            continue
        name = str(mon.get("name"))
        ox, oy = float(mon.get("x", 0)), float(mon.get("y", 0))
        proc = subprocess.Popen(
            ["/usr/bin/python3", "/run/sbx-lib/kuwai_probe_surface.py", "--socket", wayland_socket, "--output", name,
             "--x", str(px), "--y", str(py), "--w", str(pw), "--h", str(ph), "--seconds", "20"],
            env=env, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
        )
        reader = _ProbeReader(proc)
        checks = []
        try:
            if not reader.wait_for(("ready", "error"), 4.0) or reader.events[-1].get("ev") != "ready":
                err = next((e.get("message") for e in reader.events if e.get("ev") == "error"), "probe surface never mapped")
                results.append({"output": name, "ok": False, "error": err})
                ok = False
                worst = None
                continue
            time.sleep(0.15)

            def glob(local):
                return ox + px + local[0], oy + py + local[1]

            def go(action):
                seat_pointer.run(action)

            go(lambda vp: vp.move_abs(ox + px + pw + 40 - min_x, oy + py + ph + 40 - min_y, bbox_w, bbox_h))
            reader.pump(0.15)
            for tx, ty in POINTER_PROBE_TARGETS:
                gx, gy = glob((tx, ty))
                go(lambda vp, gx=gx, gy=gy: vp.move_abs(gx - min_x, gy - min_y, bbox_w, bbox_h))
                reader.wait_for(("enter", "motion"), 0.6)
                reader.pump(0.05)
                seen = reader.believed()
                checks.append({"action": "move", "at": [gx, gy], "want": [tx, ty], "seen": list(seen) if seen else None, "err": _pointer_err(seen, (tx, ty))})
            since = len(reader.events)
            go(lambda vp: vp.click(None, None, bbox_w, bbox_h))
            reader.wait_for(("button",), 0.6)
            last = POINTER_PROBE_TARGETS[-1]
            seen = reader.press_at(since)
            checks.append({"action": "click-in-place", "want": list(last), "seen": list(seen) if isinstance(seen, tuple) else seen, "err": _pointer_err(seen, last)})
            go(lambda vp: vp.move_abs(ox + px + pw + 40 - min_x, oy + py + ph + 40 - min_y, bbox_w, bbox_h))
            reader.wait_for(("leave",), 0.6)
            tx, ty = 180, 30
            gx, gy = glob((tx, ty))
            since = len(reader.events)
            go(lambda vp: vp.click(gx - min_x, gy - min_y, bbox_w, bbox_h))
            reader.wait_for(("button",), 0.6)
            seen = reader.press_at(since)
            checks.append({"action": "click-from-outside", "at": [gx, gy], "want": [tx, ty], "seen": list(seen) if isinstance(seen, tuple) else seen, "err": _pointer_err(seen, (tx, ty))})
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=2.0)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=2.0)
        missed = sum(1 for c in checks if c["err"] is None)
        out_ok = bool(checks) and missed == 0 and all(c["err"] <= tolerance for c in checks)
        out_worst = None if missed or not checks else max(c["err"] for c in checks)
        worst = None if out_worst is None or worst is None else max(worst, out_worst)
        ok = ok and out_ok
        results.append({
            "output": name,
            "scale": mon.get("scale"),
            "surface": {"x": ox + px, "y": oy + py, "w": pw, "h": ph},
            "ok": out_ok,
            "max_err": out_worst,
            "missed": missed,
            "checks": checks,
        })
    if not results:
        return {"ok": False, "code": "no_such_output", "message": f"no output named {only_output}"}
    reply = {"ok": ok, "tolerance_px": tolerance, "max_err": worst, "outputs": results}
    if not ok:
        reply.update(code="pointer_off_target", message=f"the pointer landed more than {tolerance:g} px from its target (or never reached the probe surface)")
    return reply


def start_faults(lines):
    """Services the shell built twice or left half built while it started: each one is a second copy at work."""
    found = []
    for line in lines:
        twice = re.search(r"singleton twice for the same file .*?(\w+)\.qml", line)
        fault = f"{twice[1]} started twice" if twice else "a service was left half started" if "Component creation is recursing" in line else ""
        if fault and fault not in found:
            found.append(fault)
    return found


def _read_qs_log_lines(qs_pid):
    if not qs_pid:
        return []
    by_pid = Path(f"/run/k/quickshell/by-pid/{qs_pid}")
    if not by_pid.exists():
        return []
    log_file = by_pid.resolve() / "log.qslog"
    if not log_file.is_file():
        return []
    try:
        r = subprocess.run(["/usr/bin/strings", str(log_file)], capture_output=True, text=True, timeout=3)
        return r.stdout.splitlines() if r.returncode == 0 else []
    except (OSError, subprocess.TimeoutExpired):
        return []


def _pid_descends_from(pid, ancestor_pid, proc_root=Path("/proc")):
    if not pid or not ancestor_pid:
        return False
    cur = int(pid)
    target = int(ancestor_pid)
    for _ in range(32):
        if cur == target:
            return True
        if cur <= 1:
            return False
        try:
            parts = (proc_root / str(cur) / "stat").read_text(encoding="utf-8", errors="replace").rsplit(")", 1)[1].split()
            nxt = int(parts[1])
        except (OSError, ValueError, IndexError):
            return False
        if nxt == cur:
            return False
        cur = nxt
    return False


def _match_launched_client(clients, before_addrs, app_pid, app_exited_zero, want_class=None, descends_fn=_pid_descends_from):
    new_clients = [c for c in clients if isinstance(c, dict) and c.get("address") not in before_addrs]
    if want_class:
        for c in new_clients:
            if c.get("class") == want_class or c.get("initialClass") == want_class:
                return c
        return None
    for c in new_clients:
        if c.get("pid") == app_pid or descends_fn(c.get("pid"), app_pid):
            return c
    for c in clients:
        if isinstance(c, dict) and (c.get("pid") == app_pid or descends_fn(c.get("pid"), app_pid)):
            return c
    if app_exited_zero and new_clients:
        return new_clients[0]
    return None


def _read_proc_mem_mb(pids):
    rss_kb = 0
    pss_kb = 0
    for pid in pids:
        if not pid:
            continue
        try:
            for line in Path(f"/proc/{pid}/smaps_rollup").read_text().splitlines():
                if line.startswith("Rss:"):
                    rss_kb += int(line.split()[1])
                elif line.startswith("Pss:"):
                    pss_kb += int(line.split()[1])
        except (OSError, ValueError, IndexError):
            pass
    return round(rss_kb / 1024.0, 1), round(pss_kb / 1024.0, 1)


def _read_proc_cpu_ticks(pids):
    total = 0
    for pid in pids:
        if not pid:
            continue
        try:
            parts = Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()
            total += int(parts[11]) + int(parts[12])
        except (OSError, ValueError, IndexError):
            pass
    return total


def _extract_layers(raw_layers):
    out = []
    if not isinstance(raw_layers, dict):
        return out
    for output_name, info in raw_layers.items():
        levels = info.get("levels", {}) if isinstance(info, dict) else {}
        for lvl, items in levels.items():
            for l in items if isinstance(items, list) else []:
                out.append({
                    "namespace": l.get("namespace", ""),
                    "output": output_name,
                    "level": int(lvl) if str(lvl).isdigit() else lvl,
                    "x": l.get("x", 0),
                    "y": l.get("y", 0),
                    "w": l.get("w", 0),
                    "h": l.get("h", 0),
                })
    return out


TAKEN_OVER = {"ok": False, "code": "person_has_it", "message": "the person took over"}


def _generation(path="/run/k/generation"):
    """Changes each time the person takes a desktop over; "" while nobody has."""
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)["id"]
    except FileNotFoundError:
        return ""
    except (OSError, ValueError, KeyError, TypeError):
        return None


def input_interrupted(req):
    return (("generation" in req and _generation() != req["generation"]) or
            ("expires_ms" in req and time.time() * 1000 >= req["expires_ms"]))


class ControlReader:
    """The process that reads and changes controls (lib/kuwai_elements.py): started when first needed, replaced when it hangs."""

    def __init__(self, env):
        self.env = env
        self.proc = None
        self.lock = threading.Lock()

    def ask(self, req, timeout=9.0):
        with self.lock:
            began = time.monotonic()
            reply = self._say(req, timeout)
            if reply is None and "steps" not in req and time.monotonic() - began < 1:
                reply = self._say(req, timeout)
        return reply or {"ok": False, "code": "structure_unavailable", "message": "No accessibility reply. Inspect before retrying."}

    def _say(self, req, timeout):
        if self.proc is None or self.proc.poll() is not None:
            self.proc = subprocess.Popen(["/usr/bin/python3", "-I", "/run/sbx-lib/kuwai_elements.py"], env=self.env, text=True,
                                         stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        try:
            self.proc.stdin.write(json.dumps(req) + "\n")
            self.proc.stdin.flush()
            if select.select([self.proc.stdout], [], [], timeout)[0]:
                return json.loads(self.proc.stdout.readline())
        except (OSError, ValueError):
            pass
        self.proc.kill()
        self.proc.wait()
        self.proc = None
        return None


def type_text(argv, text, env, timeout, interrupted):
    """Types text, or stops in the middle of it when the person takes over (then the exit status is None)."""
    with tempfile.TemporaryFile() as src, tempfile.TemporaryFile() as err:
        src.write(text.encode())
        src.seek(0)
        proc = subprocess.Popen(argv, stdin=src, stdout=subprocess.DEVNULL, stderr=err, env=env)
        end = time.monotonic() + timeout
        try:
            while True:
                try:
                    code = proc.wait(0.02)
                    err.seek(0)
                    return code, err.read(400).decode(errors="replace")
                except subprocess.TimeoutExpired:
                    if interrupted():
                        return None, ""
                    if time.monotonic() > end:
                        raise
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait()


def leave_selection(text, home):
    """The owner's selection as a file only this desktop's user can read; it goes when the desktop does."""
    fd, tmp = None, ""
    try:
        fd, tmp = tempfile.mkstemp(prefix=".selection-", dir=home)
        with os.fdopen(fd, "wb") as f:
            f.write(text.encode())
        os.replace(tmp, os.path.join(home, "selection.txt"))
        return True
    except OSError:
        if tmp:
            with contextlib.suppress(OSError):
                os.unlink(tmp)
        return False


def _inner_main(sid, worktree_str):
    worktree = Path(worktree_str)
    rt = Path("/run/k")
    cfg = json.loads((rt / "boot.json").read_text(encoding="utf-8"))
    shut = scope.confine()
    if not shut["keys"] or (cfg.get("net") and not shut["sockets"]):
        (rt / "ready.json").write_text(json.dumps({"ok": False, "code": "unqualified",
                                                   "message": "this kernel can't keep a sandbox away from the host's " + ("abstract sockets (Landlock ABI 6)" if shut["keys"] else "keyrings (seccomp)")}), encoding="utf-8")
        return 1
    monitors = cfg["monitors"]
    with_shell = bool(cfg.get("with_shell", True))
    shell_env = {k: str(v) for k, v in (cfg.get("shell_env") or {}).items() if shell_env_key(k)}
    if (rt / "clock.so").is_file():
        os.environ["LD_PRELOAD"] = str(rt / "clock.so")
    idle_ttl_s = int(cfg.get("idle_ttl_s", DEFAULT_IDLE_TTL_S))
    hard_deadline = float(cfg.get("hard_deadline", time.time() + DEFAULT_HARD_TTL_S))
    hypr_log = rt / "hypr-stdout.log"
    shell_log = rt / "shell-stdout.log"
    ready_file = rt / "ready.json"
    activity_file = rt / "last_activity"
    ctl_path = rt / "ctl.sock"

    children = []
    state_lock = threading.Lock()
    stop_flag = [False]

    def _on_term(_sig, _frame):
        stop_flag[0] = True

    signal.signal(signal.SIGTERM, _on_term)
    signal.signal(signal.SIGINT, _on_term)

    def spawn(argv, env, log_path=None, tied=True):
        fp = open(log_path, "ab") if log_path else subprocess.DEVNULL
        p = subprocess.Popen(
            (["/usr/bin/setpriv", "--pdeathsig", "SIGKILL", "--"] if tied else []) + argv,
            env=env,
            stdin=subprocess.DEVNULL,
            stdout=fp,
            stderr=subprocess.STDOUT if log_path else subprocess.DEVNULL,
        )
        with state_lock:
            children.append((p, fp if log_path else None))
        return p

    def write_ready(payload):
        tmp = rt / "ready.json.tmp"
        tmp.write_text(json.dumps(payload), encoding="utf-8")
        os.replace(tmp, ready_file)

    last_act_box = [time.time()]

    def touch_activity():
        now_s = time.time()
        with state_lock:
            last_act_box[0] = now_s
        try:
            activity_file.write_text(f"{now_s:.3f}\n", encoding="utf-8")
        except OSError:
            pass
        return now_s

    def cleanup_children():
        with state_lock:
            snap = list(children)
        for p, _ in reversed(snap):
            try:
                if p.poll() is None:
                    p.terminate()
            except OSError:
                pass
        deadline = time.monotonic() + 1.2
        for p, _ in reversed(snap):
            rem = max(0.0, deadline - time.monotonic())
            try:
                if p.poll() is None:
                    p.wait(timeout=rem)
            except subprocess.TimeoutExpired:
                try:
                    p.kill()
                except OSError:
                    pass
        for _, fp in snap:
            if fp is not None:
                try:
                    fp.close()
                except OSError:
                    pass
        try:
            ctl_path.unlink()
        except OSError:
            pass

    try:
        base_env = dict(os.environ)
        dbus_proc = spawn(
            ["/usr/bin/dbus-daemon", "--session", "--nofork", "--address=unix:path=/run/k/bus"],
            base_env,
        )
        for _ in range(500):
            if (rt / "bus").exists():
                break
            if dbus_proc.poll() is not None:
                write_ready({"ok": False, "code": "unqualified", "message": "private dbus-daemon exited"})
                return 1
            time.sleep(0.02)
        base_env["DBUS_SESSION_BUS_ADDRESS"] = "unix:path=/run/k/bus"
        if base_env.get("KUWAI_AGENT_DESKTOP") == "1":
            from kuwai_desk_jobs import speak_up
            speaking = threading.Thread(target=speak_up, args=(base_env, "/home/sbx"), daemon=True)
            speaking.start()
        else:
            speaking = None

        host_proc = spawn(
            ["/usr/bin/python3", "/run/sbx-lib/kuwai_wl_host.py", "/run/k/host-wl", "/dev/dri/renderD128"],
            base_env,
            rt / "wl-host.log",
        )
        for _ in range(500):
            if (rt / "host-wl").exists():
                break
            if host_proc.poll() is not None:
                write_ready({"ok": False, "code": "unqualified", "message": "private Wayland host stub exited"})
                return 1
            time.sleep(0.02)

        hypr_env = dict(base_env)
        hypr_env["WAYLAND_DISPLAY"] = "host-wl"
        hypr_proc = spawn(["/usr/bin/Hyprland", "--config", "/run/sbx.lua"], hypr_env, hypr_log)

        sig = ""
        wd = ""
        hypr_deadline = time.monotonic() + 20.0 * patience()
        while time.monotonic() < hypr_deadline and not stop_flag[0]:
            if hypr_proc.poll() is not None:
                tail = hypr_log.read_text(errors="replace")[-600:] if hypr_log.is_file() else ""
                write_ready({"ok": False, "code": "unqualified", "message": f"Hyprland exited early ({hypr_proc.returncode}): {tail}"})
                return 1
            hypr_dir = rt / "hypr"
            if hypr_dir.is_dir():
                for sub in hypr_dir.iterdir():
                    if (sub / ".socket.sock").is_socket():
                        sig = sub.name
                        break
            for w in sorted(rt.glob("wayland-*")):
                if not w.name.endswith(".lock") and w.is_socket():
                    wd = w.name
                    break
            if sig and wd:
                break
            time.sleep(0.04)
        if not sig or not wd:
            write_ready({"ok": False, "code": "timeout", "message": "Hyprland did not create IPC/Wayland sockets in time"})
            return 1

        c_env = _inner_env(sig, wd)
        ver_ok = False
        for _ in range(50):
            try:
                vr = _run_hyprctl(c_env, ["version"], json_mode=True, timeout=2.0)
                if vr.returncode == 0:
                    ver_ok = True
                    break
            except subprocess.TimeoutExpired:
                pass
            time.sleep(0.05)
        if not ver_ok:
            write_ready({"ok": False, "code": "timeout", "message": "Hyprland socket did not answer version"})
            return 1

        boot_cfg_errs = []
        try:
            cer = _run_hyprctl(c_env, ["configerrors"], json_mode=True, timeout=2.0)
            boot_cfg_errs = [e for e in json.loads(cer.stdout) if e] if cer.returncode == 0 else []
        except (ValueError, subprocess.TimeoutExpired):
            boot_cfg_errs = []

        try:
            for m in monitors:
                _run_hyprctl(c_env, ["output", "create", "headless", m["name"]], json_mode=False, timeout=10.0)
                lua_expr = (
                    f'hl.monitor({{ output = {json.dumps(m["name"])}, mode = "{m["w"]}x{m["h"]}@{m["hz"]}", '
                    f'position = "{m["x"]}x{m["y"]}", scale = {m["scale"]:g} }})'
                )
                _run_hyprctl(c_env, ["eval", lua_expr], json_mode=False, timeout=10.0)
        except subprocess.TimeoutExpired:
            write_ready({"ok": False, "code": "timeout", "message": "The private display did not finish starting."})
            return 1
        time.sleep(0.1)

        actual_outputs = []
        try:
            mr = _run_hyprctl(c_env, ["monitors"], json_mode=True, timeout=3.0)
            for m in json.loads(mr.stdout):
                if m.get("name") == "FALLBACK" or m.get("disabled"):
                    continue
                actual_outputs.append({
                    "name": m.get("name"),
                    "w": m.get("width"),
                    "h": m.get("height"),
                    "hz": round(float(m.get("refreshRate", 60)), 2),
                    "scale": m.get("scale"),
                    "x": m.get("x"),
                    "y": m.get("y"),
                })
        except (OSError, ValueError, subprocess.TimeoutExpired):
            pass

        seat_pointer = vinput.SeatPointer(f"/run/k/{wd}", timeout=3.0)
        try:
            seat_pointer.plug()
        except (OSError, vinput.VirtualPointerError):
            pass
        seat_keyboard = vinput.SeatKeyboard(f"/run/k/{wd}", timeout=3.0)
        try:
            seat_keyboard.plug()
        except (OSError, subprocess.SubprocessError, vinput.VirtualPointerError):
            pass

        shell_proc = None
        shell_loaded = False
        shell_qs_log = ""
        shell_fail_reason = ""
        if with_shell:
            qs_env = dict(c_env)
            qs_env["QSG_RENDER_LOOP"] = "basic"
            qs_env["QV4_JIT_CALL_THRESHOLD"] = "1000"
            qs_env["MALLOC_CONF"] = SHELL_MALLOC_CONF
            qs_env.update(shell_env)
            shell_proc = spawn(shell_command(worktree, rt), qs_env, shell_log)
            (rt / "kuwai").mkdir(parents=True, exist_ok=True)
            (rt / "kuwai/shell.pid").write_text(f"{shell_proc.pid}\n", encoding="utf-8")
            qs_wait = 20.0 * patience()
            qs_deadline = time.monotonic() + qs_wait
            while time.monotonic() < qs_deadline and not stop_flag[0]:
                if shell_proc.poll() is not None:
                    shell_fail_reason = f"qs exited with code {shell_proc.returncode}"
                    break
                by_pid = rt / f"quickshell/by-pid/{shell_proc.pid}"
                if by_pid.exists():
                    lp = by_pid.resolve() / "log.qslog"
                    if lp.is_file():
                        shell_qs_log = str(lp)
                        lines = _read_qs_log_lines(shell_proc.pid)
                        if any("Configuration Loaded" in ln for ln in lines):
                            shell_loaded = True
                            break
                        if any("Failed to load configuration" in ln for ln in lines):
                            caused = next((ln for ln in lines if "caused by" in ln), "Failed to load configuration")
                            shell_fail_reason = caused.strip()[:220]
                            break
                time.sleep(0.08)
            if not shell_loaded:
                write_ready({
                    "ok": False,
                    "code": "shell_failed_to_load",
                    "message": shell_fail_reason or f"Quickshell did not reach Configuration Loaded within {qs_wait:.0f}s",
                    "hypr_instance": sig,
                    "wayland_display": wd,
                    "shell_log": shell_qs_log,
                })
                return 1

            want_names = {o["name"] for o in actual_outputs}
            layer_deadline = time.monotonic() + 5.0
            while want_names and time.monotonic() < layer_deadline and not stop_flag[0]:
                try:
                    lr = _run_hyprctl(c_env, ["layers"], json_mode=True, timeout=2.0)
                    layers = _extract_layers(json.loads(lr.stdout))
                    seen_out = {l["output"] for l in layers if l["namespace"].startswith("kuwai-island")}
                    if want_names <= seen_out:
                        break
                except (OSError, ValueError, subprocess.TimeoutExpired):
                    pass
                time.sleep(0.08)

        ready_at = time.time()
        ready_qs_lines = _read_qs_log_lines(shell_proc.pid) if shell_proc else []
        ready_qs_line_count = len(ready_qs_lines)
        hypr_log_file = rt / "hypr" / sig / "hyprland.log"
        ready_hypr_line_count = len(hypr_log_file.read_text(errors="replace").splitlines()) if hypr_log_file.is_file() else 0

        if ctl_path.exists():
            ctl_path.unlink()
        srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        srv.bind(str(ctl_path))
        os.chmod(str(ctl_path), 0o600)
        srv.listen(8)

        last_act = touch_activity()
        if speaking:
            speaking.join(5)
        if cfg.get("reader"):
            orca.start(c_env, spawn, debug=cfg["reader"] == "debug")
        write_ready({
            "ok": True,
            "hypr_instance": sig,
            "wayland_display": wd,
            "outputs": actual_outputs,
            "shell_loaded": shell_loaded,
            "shell_faults": start_faults(ready_qs_lines),
            "shell_log": shell_qs_log,
            "hypr_pid": hypr_proc.pid,
            "shell_pid": shell_proc.pid if shell_proc else None,
            "ready_at": ready_at,
        })

        reader = ControlReader(c_env)
        jobs = None
        if c_env.get("KUWAI_AGENT_DESKTOP") == "1":
            from kuwai_desk_jobs import Jobs

            def open_windows():
                try:
                    listed = _run_hyprctl(c_env, ["clients"], json_mode=True, timeout=2.0)
                    return [c for c in json.loads(listed.stdout) if isinstance(c, dict)]
                except (ValueError, subprocess.TimeoutExpired):
                    return []
            jobs = Jobs(c_env, open_windows, _match_launched_client)
            from kuwai_web import Browser
            browser = Browser(c_env, "/home/sbx", input_interrupted)
            from kuwai_desk_film import Film

            def frame():
                try:
                    return subprocess.run(["/usr/bin/grim", "-t", "ppm", "-"], env=c_env, capture_output=True, timeout=3).stdout
                except subprocess.TimeoutExpired:
                    return b""
            film = Film(c_env, "/run/k", frame, input_interrupted)

        def handle_req(req):
            op = req.get("op")
            if op == "shutdown":
                stop_flag[0] = True
                return {"ok": True}
            if not req.get("passive"):
                touch_activity()
            v_ok, v_info = _verify_inner_compositor(c_env, sig)
            if not v_ok:
                return {"ok": False, "code": "not_a_sandbox_socket", "message": v_info}
            mons = v_info

            if op == "status":
                pids = [hypr_proc.pid, shell_proc.pid if shell_proc else None, host_proc.pid, dbus_proc.pid]
                t0 = _read_proc_cpu_ticks(pids)
                time.sleep(0.25)
                t1 = _read_proc_cpu_ticks(pids)
                tck = os.sysconf("SC_CLK_TCK")
                cpu_pct = round(((t1 - t0) * 100.0) / (0.25 * tck), 1)
                rss_mb, pss_mb = _read_proc_mem_mb(pids)
                outs = [
                    {
                        "name": m.get("name"),
                        "w": m.get("width"),
                        "h": m.get("height"),
                        "hz": round(float(m.get("refreshRate", 60)), 2),
                        "scale": m.get("scale"),
                        "x": m.get("x"),
                        "y": m.get("y"),
                    }
                    for m in mons
                    if m.get("name") != "FALLBACK" and not m.get("disabled")
                ]
                return {
                    "ok": True,
                    "alive": hypr_proc.poll() is None,
                    "ready": True,
                    "outputs": outs,
                    "cpu_pct": cpu_pct,
                    "rss_mb": rss_mb,
                    "pss_mb": pss_mb,
                    "shell_alive": (shell_proc.poll() is None) if shell_proc else False,
                }

            if op == "hypr":
                q = req.get("query", "")
                arg = req.get("arg")
                try:
                    q_argv, spec = _validate_hypr_query(q, arg)
                except SandboxError as exc:
                    return {"ok": False, "code": exc.code, "message": exc.message, "hint": exc.hint}
                raw_text = bool(spec.get("raw_text"))
                try:
                    r = _run_hyprctl(c_env, q_argv, json_mode=not raw_text, timeout=float(req.get("timeout", 3.0)))
                except subprocess.TimeoutExpired:
                    return {"ok": False, "code": "timeout", "message": f"hyprctl {q} timed out"}
                if r.returncode != 0:
                    return {"ok": False, "code": "hypr_failed", "message": (r.stderr or r.stdout).strip()}
                if raw_text:
                    return {"ok": True, "query": q, "data": r.stdout.splitlines()}
                try:
                    parsed = json.loads(r.stdout)
                except ValueError:
                    return {"ok": True, "query": q, "data": r.stdout.strip()}
                return {"ok": True, "query": q, "data": _sanitize_hypr_result(q, parsed)}

            if op == "ipc":
                if not with_shell or not shell_proc or shell_proc.poll() is not None:
                    return {"ok": False, "code": "not_ready", "message": "sandbox shell is not running"}
                target = str(req.get("target", ""))
                fn = str(req.get("fn", ""))
                iargs = [str(a) for a in req.get("args", [])]
                try:
                    r = subprocess.run(
                        ["/usr/bin/qs", "ipc", "-p", str(worktree / "shell"), "call", target, fn] + iargs,
                        env=c_env,
                        capture_output=True,
                        text=True,
                        timeout=float(req.get("timeout", 3.0)),
                    )
                except subprocess.TimeoutExpired:
                    return {"ok": False, "code": "timeout", "message": f"qs ipc {target} {fn} timed out"}
                out = r.stdout.strip()
                err = r.stderr.strip()
                if r.returncode != 0:
                    return {"ok": False, "code": "ipc_failed", "message": err or out or f"qs ipc exited {r.returncode}"}
                return {"ok": True, "target": target, "fn": fn, "out": out, "out_untrusted": cap_untrusted(out), "untrusted": True}

            if op == "input":
                t0 = time.monotonic()
                kind = req.get("kind")
                min_x, min_y, bbox_w, bbox_h = _monitor_bbox(mons)
                def taken_over():
                    return input_interrupted(req)

                if taken_over():
                    return dict(TAKEN_OVER)
                if kind in ("text", "key"):
                    try:
                        seat_keyboard.plug()
                    except (OSError, subprocess.SubprocessError, vinput.VirtualPointerError):
                        pass
                if kind == "text":
                    txt = str(req.get("text", ""))
                    try:
                        if "generation" in req:
                            if not vinput.type_in_jail(c_env["WAYLAND_DISPLAY"], txt, taken_over, 3.0 + len(txt) / 100):
                                return dict(TAKEN_OVER)
                            return {"ok": True, "via": "virtual-keyboard", "ms": round((time.monotonic() - t0) * 1000)}
                        code, said = type_text(["/usr/bin/wtype", "-"], txt, c_env, 3.0 + len(txt) / 100, taken_over)
                    except (OSError, vinput.VirtualPointerError):
                        return {"ok": False, "code": "input_failed", "message": "The private keyboard didn't answer."}
                    except subprocess.TimeoutExpired:
                        return {"ok": False, "code": "timeout", "message": "wtype timed out"}
                    if code is None:
                        return dict(TAKEN_OVER)
                    if code != 0:
                        return {"ok": False, "code": "input_failed", "message": said.strip() or "wtype failed"}
                    return {"ok": True, "via": "virtual-keyboard", "ms": round((time.monotonic() - t0) * 1000)}
                if kind == "key":
                    chord = str(req.get("chord", ""))
                    via_pref = str(req.get("via", "auto"))
                    try:
                        modmask, mod_names, key_raw, canon = _parse_key_chord(chord)
                    except SandboxError as exc:
                        return {"ok": False, "code": exc.code, "message": exc.message, "hint": exc.hint}
                    if via_pref in ("auto", "bind") and (modmask != 0 or via_pref == "bind"):
                        try:
                            br = _run_hyprctl(c_env, ["binds"], json_mode=True, timeout=2.5)
                            binds = json.loads(br.stdout) if br.returncode == 0 else []
                        except (ValueError, subprocess.TimeoutExpired):
                            binds = []
                        matched = None
                        for b in binds:
                            if b.get("mouse") or b.get("release") or b.get("submap", "") != "":
                                continue
                            if int(b.get("modmask", 0)) == modmask and str(b.get("key", "")).upper() == key_raw.upper():
                                matched = b
                                break
                        if matched is not None:
                            disp = str(matched.get("dispatcher", ""))
                            barg = str(matched.get("arg", ""))
                            if disp.startswith("function:"):
                                lua_id = json.dumps("|" + canon)
                                code = f"local K = kuwai and kuwai.K; local b = K and K.bind_spec[{lua_id}]; if b then K.run(b.d) end"
                                _run_hyprctl(c_env, ["eval", code], json_mode=False, timeout=2.5)
                            else:
                                d_args = ["dispatch", disp] + ([barg] if barg else [])
                                _run_hyprctl(c_env, d_args, json_mode=False, timeout=2.5)
                            return {"ok": True, "via": "bind", "chord": canon, "ms": round((time.monotonic() - t0) * 1000)}
                        if via_pref == "bind":
                            return {"ok": False, "code": "no_matching_bind", "message": f"no Hyprland bind matches {canon}"}
                    escape_code_pad = ["-k", "F24"] if mod_names and key_raw.upper() != "ESCAPE" else []
                    w_cmd = ["/usr/bin/wtype", *escape_code_pad]
                    for m in mod_names:
                        w_cmd.extend(["-M", WTYPE_MODS[m]])
                    w_key = WTYPE_KEY_ALIASES.get(key_raw.upper(), key_raw)
                    w_cmd.extend(["-k", w_key])
                    for m in reversed(mod_names):
                        w_cmd.extend(["-m", WTYPE_MODS[m]])
                    try:
                        r = subprocess.run(w_cmd, env=c_env, capture_output=True, text=True, timeout=3.0)
                    except subprocess.TimeoutExpired:
                        return {"ok": False, "code": "timeout", "message": "wtype key timed out"}
                    if r.returncode != 0:
                        return {"ok": False, "code": "input_failed", "message": r.stderr.strip() or "wtype key failed"}
                    return {"ok": True, "via": "virtual-keyboard", "chord": canon, "ms": round((time.monotonic() - t0) * 1000)}
                def pointer_action(vp):
                    if kind == "move":
                        vp.move_abs(float(req["x"]) - min_x, float(req["y"]) - min_y, bbox_w, bbox_h)
                    elif kind == "click":
                        cx = (float(req["x"]) - min_x) if req.get("x") is not None else None
                        cy = (float(req["y"]) - min_y) if req.get("y") is not None else None
                        vp.click(cx, cy, bbox_w, bbox_h, button_name=req.get("button", "left"))
                    elif kind == "push":
                        return vp.push(float(req["dx"]), float(req.get("dy", 0.0)), duration_ms=int(req.get("ms", 200)),
                                       button_name=req.get("button"), stop=taken_over)
                    elif kind == "drag":
                        return vp.drag(
                            float(req["x1"]) - min_x,
                            float(req["y1"]) - min_y,
                            float(req["x2"]) - min_x,
                            float(req["y2"]) - min_y,
                            bbox_w,
                            bbox_h,
                            duration_ms=int(req.get("ms", 300)),
                            button_name=req.get("button", "left"),
                            stop=taken_over,
                        )
                    elif kind == "scroll":
                        sx = (float(req["x"]) - min_x) if req.get("x") is not None else None
                        sy = (float(req["y"]) - min_y) if req.get("y") is not None else None
                        vp.scroll(float(req["dy"]), dx=float(req.get("dx", 0.0)), x=sx, y=sy, extent_w=bbox_w, extent_h=bbox_h)
                    elif kind == "swipe":
                        sx = (float(req["x"]) - min_x) if req.get("x") is not None else None
                        sy = (float(req["y"]) - min_y) if req.get("y") is not None else None
                        return vp.swipe(float(req["dx"]), float(req.get("dy", 0.0)), duration_ms=int(req.get("ms", 200)), x=sx, y=sy,
                                        extent_w=bbox_w, extent_h=bbox_h, lift=not req.get("rest"))
                    return None

                if kind not in ("move", "push", "click", "drag", "scroll", "swipe"):
                    return {"ok": False, "code": "bad_input", "message": f"unknown input kind: {kind}"}
                try:
                    steps = seat_pointer.run(pointer_action)
                    if taken_over():
                        return dict(TAKEN_OVER)
                    reply = {"ok": True, "via": "virtual-pointer", "ms": round((time.monotonic() - t0) * 1000)}
                    if kind in ("push", "drag", "swipe"):
                        reply["steps"] = steps
                    return reply
                except (OSError, vinput.VirtualPointerError) as exc:
                    return {"ok": False, "code": "input_failed", "message": str(exc)}

            if op == "selftest":
                try:
                    return pointer_selftest(c_env, f"/run/k/{wd}", mons, seat_pointer, only_output=req.get("output") or None,
                                            tolerance=float(req.get("tolerance", POINTER_TOLERANCE_PX)))
                except (OSError, vinput.VirtualPointerError) as exc:
                    return {"ok": False, "code": "input_failed", "message": str(exc)}

            if op == "record":
                crop = str(req.get("crop") or "")
                cm = re.fullmatch(r"(\d+)x(\d+)\+(-?\d+)\+(-?\d+)", crop)
                if not cm:
                    return {"ok": False, "code": "bad_crop", "message": f"invalid crop: {crop!r}", "hint": "use WxH+X+Y"}
                span = min(RECORD_MAX_MS, max(50, int(req.get("ms", 1000))))
                token = secrets.token_hex(6)
                region = f"{cm.group(3)},{cm.group(4)} {cm.group(1)}x{cm.group(2)}"
                frames = []
                with _own_capture(c_env, span // 1000 + 4):
                    t0 = time.monotonic()
                    while (time.monotonic() - t0) * 1000 < span and len(frames) < RECORD_MAX_FRAMES and not stop_flag[0]:
                        name = f".rec-{token}-{len(frames):03d}.ppm"
                        at = round((time.monotonic() - t0) * 1000)
                        try:
                            r = subprocess.run(["/usr/bin/grim", "-t", "ppm", "-g", region, str(rt / name)], env=c_env, capture_output=True, text=True, timeout=3.0)
                        except subprocess.TimeoutExpired:
                            break
                        if r.returncode != 0 or not (rt / name).is_file():
                            return {"ok": False, "code": "capture_failed", "message": r.stderr.strip() or f"grim exited {r.returncode}", "frames": [f["name"] for f in frames]}
                        frames.append({"name": name, "at": at})
                return {"ok": True, "frames": frames, "ms": round((time.monotonic() - t0) * 1000)}

            if op == "capture":
                t0 = time.monotonic()
                fmt = "ppm" if req.get("format") == "ppm" else "png"
                cap_name = f".cap-{secrets.token_hex(6)}.{fmt}"
                cap_path = rt / cap_name
                g_cmd = ["/usr/bin/grim", "-t", fmt]
                if req.get("output"):
                    g_cmd.extend(["-o", str(req["output"])])
                if req.get("scale"):
                    g_cmd.extend(["-s", str(req["scale"])])
                if req.get("crop") and not req.get("output"):
                    cm = re.fullmatch(r"(\d+)x(\d+)\+(-?\d+)\+(-?\d+)", str(req["crop"]))
                    if not cm:
                        return {"ok": False, "code": "bad_crop", "message": f"invalid crop: {req['crop']!r}", "hint": "use WxH+X+Y"}
                    g_cmd.extend(["-g", f"{cm.group(3)},{cm.group(4)} {cm.group(1)}x{cm.group(2)}"])
                g_cmd.append(str(cap_path))
                try:
                    with _own_capture(c_env):
                        r = subprocess.run(g_cmd, env=c_env, capture_output=True, text=True, timeout=float(req.get("timeout", 5.0)))
                except subprocess.TimeoutExpired:
                    return {"ok": False, "code": "timeout", "message": "grim timed out (check Hyprland screencopy permission)"}
                if r.returncode != 0 or not cap_path.is_file():
                    return {"ok": False, "code": "capture_failed", "message": r.stderr.strip() or f"grim exited {r.returncode}"}
                res = {"ok": True, "tmp_png": cap_name, "ms": round((time.monotonic() - t0) * 1000)}
                if req.get("layers") or req.get("elements"):
                    try:
                        lr = _run_hyprctl(c_env, ["layers"], json_mode=True, timeout=2.5)
                        res["layers"] = _extract_layers(json.loads(lr.stdout)) if lr.returncode == 0 else []
                    except (ValueError, subprocess.TimeoutExpired):
                        res["layers"] = []
                    try:
                        cr = _run_hyprctl(c_env, ["clients"], json_mode=True, timeout=2.5)
                        res["clients"] = _sanitize_clients(json.loads(cr.stdout)) if cr.returncode == 0 else []
                    except (ValueError, subprocess.TimeoutExpired):
                        res["clients"] = []
                if req.get("elements"):
                    elements = []
                    if with_shell and shell_proc and shell_proc.poll() is None:
                        for target, fn in [("island", "state"), ("lock", "state")] + [(f"islandbar-{m['name']}", "dump") for m in mons if not m.get("disabled") and m.get("name") != "FALLBACK"]:
                            try:
                                ir = subprocess.run(
                                    ["/usr/bin/qs", "ipc", "-p", str(worktree / "shell"), "call", target, fn],
                                    env=c_env,
                                    capture_output=True,
                                    text=True,
                                    timeout=2.0,
                                )
                                if ir.returncode == 0:
                                    elements.append({"source": f"{target}.{fn}", "state_untrusted": cap_untrusted(ir.stdout.strip())})
                            except (OSError, subprocess.TimeoutExpired):
                                pass
                    res["elements"] = elements
                return res

            if op == "web" and jobs:
                return browser.answer(req)

            if op == "film" and jobs:
                return film.answer(req)

            if op == "run" and jobs:
                return jobs.answer(req, lambda: input_interrupted(req), lambda: stop_flag[0])

            if op == "launch":
                t0 = time.monotonic()
                argv = req.get("argv") or []
                if not argv:
                    return {"ok": False, "code": "bad_launch", "message": "launch requires a command after --"}
                want_class = req.get("class")
                timeout_s = min(MAX_WAIT_TIMEOUT_S, max(0.1, float(req.get("timeout", 5.0))))
                try:
                    before = json.loads(_run_hyprctl(c_env, ["clients"], json_mode=True, timeout=2.0).stdout)
                    before_addrs = {c.get("address") for c in before if isinstance(c, dict)}
                except (ValueError, subprocess.TimeoutExpired):
                    before_addrs = set()
                app_log = rt / f"app-{secrets.token_hex(4)}.log" if req.get("log") else None

                def said():
                    if app_log is None:
                        return {}
                    try:
                        return {"log_untrusted": app_log.read_text(errors="replace")[-APP_LOG_TAIL:]}
                    except OSError:
                        return {}

                try:
                    if input_interrupted(req):
                        return dict(TAKEN_OVER)
                    app = spawn([str(a) for a in argv], c_env, app_log, tied=False)
                except OSError as exc:
                    return {"ok": False, "code": "launch_failed", "message": str(exc)}
                deadline = time.monotonic() + timeout_s
                matched = None
                while time.monotonic() < deadline and not stop_flag[0]:
                    try:
                        cr = _run_hyprctl(c_env, ["clients"], json_mode=True, timeout=2.0)
                        clients = json.loads(cr.stdout) if cr.returncode == 0 else []
                    except (ValueError, subprocess.TimeoutExpired):
                        clients = []
                    exited = app.poll()
                    matched = _match_launched_client(
                        clients,
                        before_addrs,
                        app.pid,
                        app_exited_zero=(exited == 0),
                        want_class=want_class,
                    )
                    if matched is not None:
                        break
                    if exited is not None and exited != 0:
                        return {"ok": False, "code": "launch_failed", "message": f"launched process exited with {exited}", **said()}
                    time.sleep(0.08)
                if matched is None:
                    return {"ok": False, "code": "timeout", "message": f"window did not map within {timeout_s:g}s", "running": app.poll() is None, "pid": app.pid, **said()}
                return {
                    "ok": True,
                    "address": matched.get("address"),
                    "class": matched.get("class") or matched.get("initialClass") or "",
                    "title_untrusted": cap_untrusted(matched.get("title", "")),
                    "at": matched.get("at", [0, 0]),
                    "size": matched.get("size", [0, 0]),
                    "pid": matched.get("pid", app.pid),
                    "ms": round((time.monotonic() - t0) * 1000),
                }

            if op == "wait":
                t0 = time.monotonic()
                layer_ns = req.get("layer")
                cls_name = req.get("class")
                log_pat = req.get("log")
                gone = bool(req.get("gone", False))
                settled = bool(req.get("settled", False))
                settle_ms = max(MIN_SETTLE_MS, min(MAX_SETTLE_MS, int(req.get("settle_ms") or DEFAULT_SETTLE_MS)))
                timeout_s = min(MAX_WAIT_TIMEOUT_S, max(0.1, float(req.get("timeout", 5.0))))
                if settled:
                    def sample_geom():
                        layers_now = []
                        clients_now = []
                        if not cls_name:
                            try:
                                lr = _run_hyprctl(c_env, ["layers"], json_mode=True, timeout=2.0)
                                layers_now = _extract_layers(json.loads(lr.stdout)) if lr.returncode == 0 else []
                            except (ValueError, subprocess.TimeoutExpired):
                                layers_now = []
                        else:
                            try:
                                cr = _run_hyprctl(c_env, ["clients"], json_mode=True, timeout=2.0)
                                clients_now = json.loads(cr.stdout) if cr.returncode == 0 else []
                            except (ValueError, subprocess.TimeoutExpired):
                                clients_now = []
                        return _wait_geometry_signature(layers_now, clients_now, layer_ns=layer_ns, cls_name=cls_name)

                    ok, settled_for, total_ms = _poll_until_settled(
                        sample_geom,
                        settle_ms=settle_ms,
                        timeout_s=timeout_s,
                        stop_check=lambda: stop_flag[0],
                    )
                    if ok:
                        return {"ok": True, "matched": True, "settled": True, "settled_ms": settled_for, "ms": total_ms}
                    return {"ok": False, "code": "timeout", "message": f"wait --settled timed out after {timeout_s:g}s"}
                regex = re.compile(log_pat) if log_pat else None
                deadline = time.monotonic() + timeout_s
                while time.monotonic() < deadline and not stop_flag[0]:
                    found = False
                    if layer_ns:
                        try:
                            lr = _run_hyprctl(c_env, ["layers"], json_mode=True, timeout=2.0)
                            layers = _extract_layers(json.loads(lr.stdout)) if lr.returncode == 0 else []
                            found = any(l["namespace"] == layer_ns and (l["w"] > 1 or l["h"] > 1) for l in layers)
                        except (ValueError, subprocess.TimeoutExpired):
                            found = False
                    elif cls_name:
                        try:
                            cr = _run_hyprctl(c_env, ["clients"], json_mode=True, timeout=2.0)
                            clients = json.loads(cr.stdout) if cr.returncode == 0 else []
                            found = any(c.get("class") == cls_name or c.get("initialClass") == cls_name for c in clients if isinstance(c, dict))
                        except (ValueError, subprocess.TimeoutExpired):
                            found = False
                    elif regex is not None:
                        hay = _read_qs_log_lines(shell_proc.pid) if shell_proc else []
                        if hypr_log_file.is_file():
                            hay.extend(hypr_log_file.read_text(errors="replace").splitlines())
                        found = any(regex.search(ln) for ln in hay)
                    if (not found) if gone else found:
                        return {"ok": True, "matched": True, "ms": round((time.monotonic() - t0) * 1000)}
                    time.sleep(0.08)
                return {"ok": False, "code": "timeout", "message": f"wait timed out after {timeout_s:g}s"}

            if op == "selection" and c_env.get("KUWAI_AGENT_DESKTOP") == "1":
                text = req.get("text")
                if isinstance(text, str) and 0 < len(text.encode()) <= 8192 and leave_selection(text, "/home/sbx"):
                    return {"ok": True}
                return {"ok": False, "code": "share_failed", "message": "Could not share the selection."}

            if op == "elements":
                return reader.ask(req)

            if op == "act":
                argv = [str(a) for a in (req.get("argv") or [])]
                if not argv or argv[0] not in ACT_SUBCOMMANDS:
                    return {"ok": False, "code": "bad_act", "message": "act takes one of: " + ", ".join(ACT_SUBCOMMANDS)}
                t0 = time.monotonic()
                try:
                    r = subprocess.run(["/usr/bin/python3", "-I", str(worktree / "bin" / "kuwai-act")] + argv, env=c_env,
                                       input=str(req.get("stdin") or ""), capture_output=True, text=True,
                                       timeout=min(MAX_WAIT_TIMEOUT_S, max(1.0, float(req.get("timeout", 30.0)))))
                except subprocess.TimeoutExpired:
                    return {"ok": False, "code": "timeout", "message": "kuwai act timed out"}
                docs = []
                for line in r.stdout.splitlines():
                    try:
                        docs.append(json.loads(line))
                    except ValueError:
                        pass
                return {"ok": True, "exit": r.returncode, "out": docs, "ms": round((time.monotonic() - t0) * 1000)}

            if op == "logs":
                since_ready = bool(req.get("since_ready", False))
                max_lines = int(req.get("lines", 200))
                only_errors = bool(req.get("errors", False))
                hypr_lines = hypr_log_file.read_text(errors="replace").splitlines() if hypr_log_file.is_file() else []
                if since_ready:
                    hypr_lines = hypr_lines[ready_hypr_line_count:]
                shell_lines = _read_qs_log_lines(shell_proc.pid) if shell_proc else []
                if not shell_lines and shell_log.is_file():
                    shell_lines = shell_log.read_text(errors="replace").splitlines()
                if since_ready:
                    shell_lines = shell_lines[ready_qs_line_count:]
                blocked = []
                bf = rt / "blocked.jsonl"
                if bf.is_file():
                    for ln in bf.read_text(errors="replace").splitlines():
                        try:
                            blocked.append(json.loads(ln))
                        except ValueError:
                            pass
                try:
                    cer = _run_hyprctl(c_env, ["configerrors"], json_mode=True, timeout=2.0)
                    cfg_errs = [e for e in json.loads(cer.stdout) if e] if cer.returncode == 0 else []
                except (ValueError, subprocess.TimeoutExpired):
                    cfg_errs = []
                cfg_errs = boot_cfg_errs + [e for e in cfg_errs if e not in boot_cfg_errs]
                errors = [ln for ln in shell_lines if ERROR_PATTERNS.search(ln)]
                errors.extend(f"hypr-config: {e}" for e in cfg_errs)
                if only_errors:
                    return {"ok": True, "errors": errors[-max_lines:], "blocked": blocked[-max_lines:], "configerrors": cfg_errs}
                return {
                    "ok": True,
                    "hypr": hypr_lines[-max_lines:],
                    "shell": shell_lines[-max_lines:],
                    "errors": errors[-max_lines:],
                    "blocked": blocked[-max_lines:],
                    "configerrors": cfg_errs,
                }

            return {"ok": False, "code": "bad_request", "message": f"unknown ctl op: {op}"}

        req_sem = threading.Semaphore(MAX_CONCURRENT_CTL)

        def serve_conn(conn):
            acquired = req_sem.acquire(blocking=False)
            try:
                if not acquired:
                    try:
                        conn.sendall((json.dumps({"ok": False, "code": "too_many_requests", "message": "too many concurrent sandbox control requests"}) + "\n").encode("utf-8"))
                    except OSError:
                        pass
                    return
                conn.settimeout(5.0)
                raw = b""
                while not raw.endswith(b"\n"):
                    chunk = conn.recv(65536)
                    if not chunk:
                        break
                    raw += chunk
                req = json.loads(raw.decode("utf-8", errors="replace")) if raw.strip() else {}
                reply = handle_req(req)
                conn.sendall((json.dumps(reply) + "\n").encode("utf-8"))
            except Exception as exc:
                try:
                    conn.sendall((json.dumps({"ok": False, "code": "internal_error", "message": str(exc)}) + "\n").encode("utf-8"))
                except OSError:
                    pass
            finally:
                if acquired:
                    req_sem.release()
                try:
                    conn.close()
                except OSError:
                    pass

        try:
            while not stop_flag[0]:
                if hypr_proc.poll() is not None:
                    break
                now = time.time()
                with state_lock:
                    idle_since = last_act_box[0]
                if now >= hard_deadline or (now - idle_since) >= idle_ttl_s:
                    break
                readable, _, _ = select.select([srv], [], [], 0.5)
                if not readable:
                    continue
                conn, _ = srv.accept()
                threading.Thread(target=serve_conn, args=(conn,), daemon=True).start()
        finally:
            srv.close()
    finally:
        cleanup_children()
    return 0


def _supervisor_main(sid):
    base = sandbox_base_dir()
    meta_dir = base / f"{sid}.d"
    rt_dir = base / sid
    leftovers.exit_cleanly_on_term()
    leftovers.claim(meta_dir)
    leftovers.claim(rt_dir)
    sup_log = meta_dir / "supervisor.log"
    bwrap_proc = None

    def log_event(event, **fields):
        try:
            with open(sup_log, "a", encoding="utf-8") as fp:
                fp.write(json.dumps({"event": event, "id": sid, "at": round(time.time(), 3), **fields}) + "\n")
        except OSError:
            pass

    try:
        spec = json.loads((meta_dir / "launch.json").read_text(encoding="utf-8"))
        argv = spec["bwrap_argv"]
        log_event("start", pid=os.getpid(), worktree=spec["worktree"])
        bwrap_proc = subprocess.Popen(
            ["/usr/bin/setpriv", "--pdeathsig", "SIGTERM", "--"] + argv,
            env={"PATH": "/usr/bin:/bin"},
            stdin=subprocess.DEVNULL,
            stdout=open(meta_dir / "bwrap.log", "ab"),
            stderr=subprocess.STDOUT,
        )
        rc = bwrap_proc.wait()
        log_event("exit", returncode=rc)
        if rc != 0:
            time.sleep(REASON_READ_S)
            print((meta_dir / "bwrap.log").read_text(errors="replace")[-APP_LOG_TAIL:], file=sys.stderr)
    except leftovers.Terminated:
        log_event("sigterm")
        if bwrap_proc is not None and bwrap_proc.poll() is None:
            bwrap_proc.terminate()
            try:
                bwrap_proc.wait(timeout=1.5)
            except subprocess.TimeoutExpired:
                bwrap_proc.kill()
                bwrap_proc.wait(timeout=1.0)
    finally:
        if bwrap_proc is not None and bwrap_proc.poll() is None:
            bwrap_proc.kill()
        shutil.rmtree(rt_dir, ignore_errors=True)
        shutil.rmtree(meta_dir, ignore_errors=True)
    return 0


def _has_systemd_user():
    if not shutil.which("systemd-run") or not shutil.which("systemctl"):
        return False
    try:
        r = subprocess.run(["systemctl", "--user", "is-system-running"], capture_output=True, text=True, timeout=2)
        return r.stdout.strip() in ("running", "degraded")
    except (OSError, subprocess.TimeoutExpired):
        return False


def supervisor_env(env):
    out = {"PATH": "/usr/bin:/bin", "HOME": str(Path.home())}
    for key in ("XDG_RUNTIME_DIR", "XDG_STATE_HOME", "XDG_CACHE_HOME", "KUWAI_SBX_BASE"):
        if env.get(key):
            out[key] = env[key]
    return out


def boot_session(base, sid, unit_name, sup_argv, env, hard_ttl_s, limits=None, unit_props=(), hint="kuwai-sandbox-session doctor"):
    """Start the supervisor (its own systemd unit when there is a user manager) and wait until the jail answers."""
    rt_dir = base / sid
    meta_dir = base / f"{sid}.d"
    use_unit = _has_systemd_user() and not env.get("KUWAI_SBX_NO_SYSTEMD")
    sup_env = supervisor_env(env)
    sup_pid = None
    if use_unit:
        sd_cmd = [
            "systemd-run", "--user", f"--unit={unit_name}", "--collect", "--quiet",
            "-p", "KillMode=control-group",
            "-p", f"RuntimeMaxSec={hard_ttl_s}",
        ]
        for key, value in {**SESSION_LIMITS, **(limits or {})}.items():
            sd_cmd.extend(["-p", f"{key}={value}"])
        for prop in unit_props:
            sd_cmd.extend(["-p", prop])
        for k, v in sup_env.items():
            sd_cmd.append(f"--setenv={k}={v}")
        sd_cmd.append("--")
        sd_cmd.extend(sup_argv)
        sr = subprocess.run(sd_cmd, capture_output=True, text=True, timeout=10)
        if sr.returncode != 0:
            raise SandboxError("start_failed", f"systemd-run failed: {sr.stderr.strip()}", "check systemd --user")
    else:
        unit_name = None
        p = subprocess.Popen(
            sup_argv,
            env=sup_env,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        sup_pid = p.pid

    ready_file = rt_dir / "ready.json"
    ready_wait = 30.0 * patience()
    deadline = time.monotonic() + ready_wait
    ready_data = None
    while time.monotonic() < deadline:
        if ready_file.is_file():
            try:
                ready_data = json.loads(ready_file.read_text(encoding="utf-8"))
                break
            except ValueError:
                pass
        if not meta_dir.exists():
            break
        time.sleep(0.06)

    if ready_data is None:
        _force_stop(base, sid, unit_name)
        raise SandboxError("timeout", f"sandbox did not become ready within {ready_wait:.0f}s", f"check: {hint}")
    if not ready_data.get("ok"):
        code = ready_data.get("code", "start_failed")
        msg = ready_data.get("message", "sandbox failed to start")
        _force_stop(base, sid, unit_name)
        raise SandboxError(code, msg, hint if code == "unqualified" else "fix the error and retry start", exit_code=2 if code == "unqualified" else 1)

    if use_unit:
        try:
            pr = subprocess.run(["systemctl", "--user", "show", "-p", "MainPID", "--value", unit_name], capture_output=True, text=True, timeout=3)
            sup_pid = int(pr.stdout.strip()) if pr.stdout.strip().isdigit() else None
        except (OSError, ValueError, subprocess.TimeoutExpired):
            sup_pid = None
    return ready_data, sup_pid, unit_name


def require_host(env, binaries):
    """The render node, or the reason this machine can't hold a private desktop."""
    for binary, pkg in binaries:
        if not shutil.which(binary):
            raise SandboxError("unqualified", f"missing required binary: {binary}", f"install {pkg}", exit_code=2)
    if not Path("/usr/share/glvnd/egl_vendor.d/50_mesa.json").is_file():
        raise SandboxError("unqualified", "missing Mesa EGL vendor file", "install mesa", exit_code=2)
    render = find_non_nvidia_render_node(Path(env.get("KUWAI_SBX_DRI_DIR", "/dev/dri")))
    if render is None:
        raise SandboxError("unqualified", "no render node", "headless Hyprland requires a non-NVIDIA render node under /dev/dri", exit_code=2)
    return render


JAIL_BINARIES = (("bwrap", "bubblewrap"), ("Hyprland", "hyprland"), ("hyprctl", "hyprland"), ("grim", "grim"), ("wtype", "wtype"), ("dbus-daemon", "dbus"), ("setpriv", "util-linux"))


def cmd_start(args, env=None):
    t0 = time.monotonic()
    env = os.environ if env is None else env
    shell_env = parse_shell_env(getattr(args, "shell_env", None))
    base = sandbox_base_dir(env)
    reap_dead_sandboxes(base)
    prune_caches(env)

    max_sbx = int(env.get("KUWAI_SBX_MAX", str(DEFAULT_MAX_SANDBOXES)))
    live_list = [s for s in list_sandboxes(base, reap=False) if s["alive"]]
    if len(live_list) >= max_sbx:
        raise SandboxError(
            "too_many_sandboxes",
            f"already running {len(live_list)} sandboxes (cap {max_sbx})",
            "stop one with: kuwai-sandbox-session stop <id>",
            extra={"running": [{"id": s["id"], "worktree": s["worktree"], "idle_s": s["idle_s"]} for s in live_list]},
        )

    worktree, is_live_checkout = validate_worktree(args.worktree)
    monitors = parse_monitors_spec(args.monitors)
    idle_ttl_s = parse_duration_s(args.ttl, DEFAULT_IDLE_TTL_S)
    hard_ttl_s = parse_duration_s(args.hard_ttl, DEFAULT_HARD_TTL_S)

    render = require_host(env, JAIL_BINARIES if args.no_shell else JAIL_BINARIES + (("qs", "quickshell"),))

    sid = allocate_id(base, args.id)
    rt_dir = base / sid
    meta_dir = base / f"{sid}.d"
    check_sun_path_budget(rt_dir)

    rt_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
    meta_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
    for sub in ("kuwai", "voxtype"):
        (rt_dir / sub).mkdir(mode=0o700, exist_ok=True)
    leftovers.claim(rt_dir)
    leftovers.claim(meta_dir)
    slow = getattr(args, "slow", None)

    try:
        for part in ("clock.so", "clock") if slow else ():
            shutil.copy(Path(slow) / part, rt_dir / part)
        seed_fake_home(meta_dir / "home", worktree, seed_name=args.seed)
        locale_conf = getattr(args, "locale_conf", None)
        if locale_conf:
            seed_locale_conf(meta_dir / "home", Path(locale_conf))
        write_shims(meta_dir / "shims")
        if not args.no_shell:
            seed_lock_password(meta_dir)
        write_synthetic_passwd_group(meta_dir)
        (meta_dir / "sbx.lua").write_text(render_bootstrap_lua(worktree, monitors, xwayland=args.xwayland, film=args.film), encoding="utf-8")

        now = time.time()
        hard_deadline = now + hard_ttl_s
        reader_root = None
        if getattr(args, "reader", None):
            reader_root = orca.usable(args.reader)
            if reader_root is None:
                raise SandboxError("no_reader", f"no Orca in {args.reader}", "python -I tests/reader/fetch.py DIR puts one there", exit_code=2)
        (rt_dir / "boot.json").write_text(
            json.dumps({
                "id": sid,
                "reader": ("debug" if args.reader_debug else "on") if reader_root else "",
                "worktree": str(worktree),
                "monitors": monitors,
                "with_shell": not args.no_shell,
                "net": bool(args.net),
                "shell_env": shell_env,
                "idle_ttl_s": idle_ttl_s,
                "hard_deadline": hard_deadline,
            }),
            encoding="utf-8",
        )

        qml_cache = worktree_qml_cache_dir(worktree, env)
        fc_cache = fontconfig_cache_dir(env)
        mesa_cache = mesa_cache_dir(env)
        bwrap_argv = build_bwrap_argv(
            sid=sid,
            worktree=worktree,
            rt_dir=rt_dir,
            meta_dir=meta_dir,
            render_node_path=render["path"],
            allow_net=args.net,
            env=env,
            qml_cache=qml_cache,
            fc_cache=fc_cache,
            mesa_cache=mesa_cache,
            lang=None if locale_conf else "C.UTF-8",
            binds=[*opt_binds(getattr(args, "opt", None)), *([("--ro-bind", reader_root, orca.ROOT)] if reader_root else [])],
        )
        (meta_dir / "launch.json").write_text(
            json.dumps({"worktree": str(worktree), "bwrap_argv": bwrap_argv}),
            encoding="utf-8",
        )

        ready_data, sup_pid, unit_name = boot_session(
            base, sid, f"kuwai-sbx-{sid}.service",
            [sys.executable, str(TOOL_ROOT / "bin/kuwai-sandbox-session"), "_run", sid], env, hard_ttl_s, limits=SLOW_LIMITS if slow else None)

        host_shell_log = translate_jail_runtime_path(rt_dir, ready_data.get("shell_log", ""))
        state = {
            "id": sid,
            "worktree": str(worktree),
            "live_checkout": is_live_checkout,
            "created_at": now,
            "expires_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(hard_deadline)),
            "idle_ttl_s": idle_ttl_s,
            "hard_ttl_s": hard_ttl_s,
            "hypr_instance": ready_data["hypr_instance"],
            "wayland_display": ready_data["wayland_display"],
            "outputs": ready_data["outputs"],
            "shell_loaded": ready_data["shell_loaded"],
            "shell_log": host_shell_log,
            "render_node": render,
            "net": bool(args.net),
            "xwayland": bool(args.xwayland),
            "unit": unit_name,
            "pid": sup_pid,
            "ready": True,
            "captures": [],
        }
        (meta_dir / "state.json").write_text(json.dumps(state, indent=2) + "\n", encoding="utf-8")
        return {
            "ok": True,
            "id": sid,
            "cmd": "start",
            "worktree": str(worktree),
            "live_checkout": is_live_checkout,
            "outputs": ready_data["outputs"],
            "hypr": {"instance": ready_data["hypr_instance"]},
            "shell": {"loaded": ready_data["shell_loaded"], "faults": ready_data.get("shell_faults", []), "log": host_shell_log},
            "render": render,
            "net": bool(args.net),
            "pid": sup_pid,
            "unit": unit_name,
            "expires_at": state["expires_at"],
            "ms": round((time.monotonic() - t0) * 1000),
        }
    except BaseException:
        _force_stop(base, sid, f"kuwai-sbx-{sid}.service" if _has_systemd_user() else None)
        raise


def _force_stop(base, sid, unit_name=None):
    meta_dir = base / f"{sid}.d"
    rt_dir = base / sid
    ctl = rt_dir / "ctl.sock"
    if ctl.exists() and not ctl.is_symlink():
        try:
            ctl_request(ctl, {"op": "shutdown"}, timeout=1.0)
        except SandboxError:
            pass
    owner_pid = None
    try:
        owner_pid = int((meta_dir / leftovers.OWNER).read_text().split()[0])
    except (OSError, ValueError, IndexError):
        pass
    if unit_name and _has_systemd_user():
        try:
            subprocess.run(["systemctl", "--user", "stop", unit_name], capture_output=True, text=True, timeout=4)
        except (OSError, subprocess.TimeoutExpired):
            try:
                subprocess.run(["systemctl", "--user", "kill", "-s", "KILL", unit_name], capture_output=True, text=True, timeout=2)
            except (OSError, subprocess.TimeoutExpired):
                pass
    elif owner_pid and leftovers.owner_alive(meta_dir):
        try:
            os.kill(owner_pid, signal.SIGTERM)
        except OSError:
            pass
        end = time.monotonic() + 1.5
        while time.monotonic() < end and leftovers.owner_alive(meta_dir):
            time.sleep(0.05)
        if leftovers.owner_alive(meta_dir):
            try:
                os.kill(owner_pid, signal.SIGKILL)
            except OSError:
                pass
    end = time.monotonic() + 1.5
    while time.monotonic() < end and (rt_dir.exists() or meta_dir.exists()):
        if not leftovers.owner_alive(meta_dir):
            shutil.rmtree(rt_dir, ignore_errors=True)
            shutil.rmtree(meta_dir, ignore_errors=True)
            break
        time.sleep(0.05)
    shutil.rmtree(rt_dir, ignore_errors=True)
    shutil.rmtree(meta_dir, ignore_errors=True)


def cmd_stop(args, env=None):
    t0 = time.monotonic()
    env = os.environ if env is None else env
    base = sandbox_base_dir(env)
    reap_dead_sandboxes(base)
    if args.all:
        wt_filter = str(Path(args.worktree).expanduser().resolve()) if args.worktree else None
        stopped = []
        kept = []
        for s in list_sandboxes(base, reap=False):
            if wt_filter and s["worktree"] != wt_filter:
                continue
            meta_dir = base / f"{s['id']}.d"
            caps = []
            try:
                caps = json.loads((meta_dir / "state.json").read_text()).get("captures", [])
            except (OSError, ValueError):
                pass
            _force_stop(base, s["id"], s.get("unit"))
            stopped.append(s["id"])
            kept.extend(caps)
        return {
            "ok": True,
            "cmd": "stop",
            "stopped": stopped,
            "stopped_in_ms": round((time.monotonic() - t0) * 1000),
            "captures_kept": kept,
        }
    sid = validate_id(args.id)
    meta_dir = base / f"{sid}.d"
    rt_dir = base / sid
    if not meta_dir.exists() and not rt_dir.exists():
        return {"ok": True, "id": sid, "cmd": "stop", "already": True, "stopped_in_ms": 0, "captures_kept": []}
    unit_name = None
    caps = []
    try:
        st = json.loads((meta_dir / "state.json").read_text(encoding="utf-8"))
        unit_name = st.get("unit")
        caps = st.get("captures", [])
    except (OSError, ValueError):
        pass
    _force_stop(base, sid, unit_name)
    return {
        "ok": True,
        "id": sid,
        "cmd": "stop",
        "stopped_in_ms": round((time.monotonic() - t0) * 1000),
        "captures_kept": caps,
    }


def _png_dimensions(path):
    try:
        with open(path, "rb") as fp:
            hdr = fp.read(24)
        if len(hdr) >= 24 and hdr[:8] == b"\x89PNG\r\n\x1a\n":
            w, h = struct.unpack(">II", hdr[16:24])
            return w, h
    except OSError:
        pass
    return 0, 0


def take_jail_file(rt_dir, name, pattern, hint=""):
    """The bytes of a file the jail wrote in its runtime folder, never one it only points at."""
    if not pattern.fullmatch(name):
        raise SandboxError("not_a_sandbox_socket", f"sandbox returned an unexpected capture name: {cap_untrusted(name)!r}", hint)
    src = rt_dir / name
    try:
        fd = os.open(str(src), os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC)
    except OSError as exc:
        raise SandboxError("capture_failed", f"capture file unreadable: {exc}", hint)
    with os.fdopen(fd, "rb") as fp:
        st = os.fstat(fp.fileno())
        if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid() or st.st_size > CAPTURE_MAX_BYTES:
            raise SandboxError("not_a_sandbox_socket", "sandbox capture is not a plain file it wrote", hint)
        data = fp.read(CAPTURE_MAX_BYTES + 1)
    src.unlink(missing_ok=True)
    return data


def cmd_capture(args, env=None):
    env = os.environ if env is None else env
    base = sandbox_base_dir(env)
    meta_dir, rt_dir, state, ctl_sock = load_live_sandbox(base, args.id)
    reply = ctl_request(
        ctl_sock,
        {
            "op": "capture",
            "output": args.output,
            "crop": args.crop,
            "scale": args.scale,
            "layers": args.layers,
            "elements": args.elements,
            "timeout": args.timeout,
        },
        timeout=args.timeout + 3.0,
    )
    if not reply.get("ok"):
        raise SandboxError(reply.get("code", "capture_failed"), reply.get("message", "capture failed"), reply.get("hint", ""))
    png_bytes = take_jail_file(rt_dir, str(reply.get("tmp_png", "")), CAPTURE_NAME_RE, f"kuwai-sandbox-session stop {args.id}")
    if png_bytes[:8] != b"\x89PNG\r\n\x1a\n":
        raise SandboxError("capture_failed", "sandbox capture is not a PNG", f"kuwai-sandbox-session logs {args.id}")
    if args.out:
        dest = Path(args.out).expanduser().resolve()
        dest.parent.mkdir(parents=True, exist_ok=True)
    else:
        cap_dir = cache_root(env) / "captures" / args.id
        cap_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
        dest = cap_dir / f"cap-{int(time.time() * 1000)}.png"
    if args.crop and args.output:
        cm = re.fullmatch(r"(\d+)x(\d+)\+(-?\d+)\+(-?\d+)", str(args.crop))
        if not cm:
            raise SandboxError("bad_crop", f"invalid crop: {args.crop!r}", "use WxH+X+Y", exit_code=64)
        import io
        from PIL import Image
        cw, ch, cx, cy = int(cm.group(1)), int(cm.group(2)), int(cm.group(3)), int(cm.group(4))
        img = Image.open(io.BytesIO(png_bytes))
        img.crop((max(0, cx), max(0, cy), min(img.width, cx + cw), min(img.height, cy + ch))).save(dest, format="PNG")
    else:
        dest.write_bytes(png_bytes)
    w, h = _png_dimensions(dest)
    size_bytes = dest.stat().st_size if dest.is_file() else 0
    state.setdefault("captures", []).append(str(dest))
    (meta_dir / "state.json").write_text(json.dumps(state, indent=2) + "\n", encoding="utf-8")
    out = {"ok": True, "id": args.id, "cmd": "capture", "png": str(dest), "w": w, "h": h, "bytes": size_bytes, "ms": reply.get("ms", 0)}
    if "layers" in reply:
        out["layers"] = reply["layers"]
    if "clients" in reply:
        out["clients"] = reply["clients"]
    if "elements" in reply:
        out["elements"] = reply["elements"]
    return out


def cmd_record(args, env=None):
    env = os.environ if env is None else env
    base = sandbox_base_dir(env)
    meta_dir, rt_dir, state, ctl_sock = load_live_sandbox(base, args.id)
    span = min(RECORD_MAX_MS, max(50, int(args.ms)))
    reply = ctl_request(ctl_sock, {"op": "record", "crop": args.crop, "ms": span}, timeout=span / 1000 + 10.0)
    names = [f.get("name", "") if isinstance(f, dict) else "" for f in reply.get("frames", [])]
    dest = Path(args.out).expanduser().resolve() if args.out else cache_root(env) / "records" / args.id / f"rec-{int(time.time() * 1000)}"
    dest.mkdir(mode=0o700, parents=True, exist_ok=True)
    kept = []
    for i, f in enumerate(reply.get("frames", [])):
        name = names[i]
        if not RECORD_NAME_RE.fullmatch(name):
            raise SandboxError("not_a_sandbox_socket", f"sandbox returned an unexpected frame name: {cap_untrusted(name)!r}", f"kuwai-sandbox-session stop {args.id}")
        src = rt_dir / name
        try:
            fd = os.open(str(src), os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC)
        except OSError:
            continue
        with os.fdopen(fd, "rb") as fp:
            st = os.fstat(fp.fileno())
            if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid() or st.st_size > CAPTURE_MAX_BYTES:
                raise SandboxError("not_a_sandbox_socket", "sandbox frame is not a plain file it wrote", f"kuwai-sandbox-session stop {args.id}")
            raw = fp.read(CAPTURE_MAX_BYTES + 1)
        src.unlink(missing_ok=True)
        if raw[:2] != b"P6":
            continue
        import io
        from PIL import Image
        out = dest / f"{i:03d}-{int(f.get('at', 0)):05d}ms.png"
        Image.open(io.BytesIO(raw)).save(out, format="PNG")
        kept.append(str(out))
    if not reply.get("ok"):
        raise SandboxError(reply.get("code", "record_failed"), reply.get("message", "record failed"), reply.get("hint", ""))
    return {"ok": True, "id": args.id, "cmd": "record", "dir": str(dest), "frames": len(kept), "ms": reply.get("ms", 0)}


HELP_EPILOG = """Examples:
  kuwai-sandbox-session start --worktree .worktrees/my-fix --monitors dual
  kuwai-sandbox-session wait  k7q2 --layer kuwai-islandbar
  kuwai-sandbox-session input k7q2 move 960 8 && kuwai-sandbox-session input k7q2 click
  kuwai-sandbox-session capture k7q2 --output HEADLESS-1 --crop 800x200+560+0 --layers
  kuwai-sandbox-session ipc   k7q2 island state
  kuwai-sandbox-session hypr  k7q2 monitors
  kuwai-sandbox-session logs  k7q2 --errors
  kuwai-sandbox-session stop  k7q2

Every subcommand prints exactly one JSON object to stdout (including errors).
Exit codes: 0 ok, 1 action failed, 2 unqualified host, 64 usage error.
"""


class JsonArgumentParser(argparse.ArgumentParser):
    def error(self, message):
        raise SandboxError("usage", message, f"run: {self.prog} --help", exit_code=64)


def build_parser():
    ap = JsonArgumentParser(
        prog="kuwai-sandbox-session",
        description=(
            "Ephemeral, bwrap-isolated headless Hyprland 0.57 + Quickshell session sandbox for kuwai. "
            "Boots any worktree's real hypr/ and shell/ without ever touching the owner's live desktop, "
            "live sockets, home directory, or NVIDIA dGPU."
        ),
        epilog=HELP_EPILOG,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    ap.add_argument("-v", "--verbose", action="store_true", help="log human progress to stderr")
    sub = ap.add_subparsers(dest="cmd", metavar="COMMAND")

    p_start = sub.add_parser("start", help="boot a new isolated headless Hyprland + Quickshell sandbox")
    p_start.add_argument("--worktree", required=True, help="path to a kuwai checkout or worktree (bound read-only)")
    p_start.add_argument("--monitors", default="single", help="single, dual, or comma-separated WxH[@HZ][:SCALE][+X+Y]")
    p_start.add_argument("--id", default=None, help="explicit short sandbox id (default: 4-char base32)")
    p_start.add_argument("--net", action="store_true", help="share network namespace (off by default)")
    p_start.add_argument("--ttl", default="10m", help="idle timeout before auto-stop (default: 10m)")
    p_start.add_argument("--hard-ttl", default="2h", help="maximum session lifetime (default: 2h)")
    p_start.add_argument("--seed", default=None, help="seed fake home from tests/ui/scenes.json")
    p_start.add_argument("--film", action="store_true", help="let a recorder inside the sandbox copy its screen (site/clips)")
    p_start.add_argument("--slow", metavar="DIR", help="run the desktop on the clock in DIR (clock.so and clock, made by site/clips/stage.py)")
    p_start.add_argument("--xwayland", action="store_true", help="enable Xwayland inside the sandbox")
    p_start.add_argument("--no-shell", action="store_true", help="boot Hyprland only without Quickshell")
    p_start.add_argument("--locale-conf", default=None, metavar="FILE", help="start without LANG, with FILE as the fake home's ~/.config/locale.conf (a session the greeter started)")
    p_start.add_argument("--opt", action="append", default=[], metavar="NAME", help="show the sandbox the application folder /opt/NAME, read-only (repeatable)")
    p_start.add_argument("--reader", metavar="DIR", help="run Orca in the sandbox, from the folder tests/reader/fetch.py filled; what it says is written down (see `said`)")
    p_start.add_argument("--reader-debug", action="store_true", help="keep Orca's own long log too (orca-debug.log; it slows Orca down)")
    p_start.add_argument("--shell-env", action="append", default=[], metavar="KEY=VALUE", help="set MALLOC_CONF or a QSG_/QT_/QML_/QV4_ variable for the shell (repeatable)")

    p_said = sub.add_parser("said", help="what the sandbox's screen reader said, one entry for each thing")
    p_said.add_argument("id")
    p_said.add_argument("--since", type=float, default=0.0, metavar="TIME", help="only what came after this time (seconds since 1970, as in `at`)")

    sub.add_parser("list", help="list active sandboxes (reaps dead folders first)")

    p_status = sub.add_parser("status", help="report health, outputs, CPU, RSS/PSS and expiry for a sandbox")
    p_status.add_argument("id")

    p_launch = sub.add_parser("launch", help="start an app inside the sandbox namespace and wait for its window")
    p_launch.add_argument("id")
    p_launch.add_argument("--class", dest="app_class", default=None, help="wait for a window with this class")
    p_launch.add_argument("--timeout", type=float, default=5.0)
    p_launch.add_argument("argv", nargs="*", help="command after --")

    p_act = sub.add_parser("act", help="run kuwai act inside the sandbox (its desktop, never yours)")
    p_act.add_argument("id")
    p_act.add_argument("--stdin", default="", help="text for kuwai act's standard input (a plan for `plan -`)")
    p_act.add_argument("--timeout", type=float, default=30.0)
    p_act.add_argument("argv", nargs="*", help="kuwai act arguments after --")

    p_input = sub.add_parser("input", help="send keyboard or pointer input strictly into the sandbox")
    p_input.add_argument("id")
    in_sub = p_input.add_subparsers(dest="kind", metavar="ACTION")
    p_key = in_sub.add_parser("key", help="press a key or chord (e.g. SUPER+T, Return)")
    p_key.add_argument("chord")
    p_key.add_argument("--via", choices=["auto", "bind", "virtual-keyboard"], default="auto")
    p_text = in_sub.add_parser("text", help="type literal text via virtual keyboard")
    p_text.add_argument("text")
    p_move = in_sub.add_parser("move", help="move virtual pointer to global X Y")
    p_move.add_argument("x", type=float)
    p_move.add_argument("y", type=float)
    p_push = in_sub.add_parser("push", help="move by DX DY as a mouse does, optionally with a button held")
    p_push.add_argument("dx", type=float)
    p_push.add_argument("dy", type=float, nargs="?", default=0.0)
    p_push.add_argument("--ms", type=int, default=200)
    p_push.add_argument("--button", choices=sorted(vinput.BUTTON_CODES), default=None)
    p_click = in_sub.add_parser("click", help="click virtual pointer at optional X Y")
    p_click.add_argument("coords", nargs="*", type=float)
    p_click.add_argument("--button", choices=sorted(vinput.BUTTON_CODES), default="left")
    p_drag = in_sub.add_parser("drag", help="drag virtual pointer with timed frames")
    p_drag.add_argument("x1", type=float)
    p_drag.add_argument("y1", type=float)
    p_drag.add_argument("x2", type=float)
    p_drag.add_argument("y2", type=float)
    p_drag.add_argument("--ms", type=int, default=300)
    p_drag.add_argument("--button", choices=sorted(vinput.BUTTON_CODES), default="left")
    p_scroll = in_sub.add_parser("scroll", help="scroll virtual pointer wheel")
    p_scroll.add_argument("dy", type=float)
    p_scroll.add_argument("--dx", type=float, default=0.0)
    p_scroll.add_argument("--x", type=float, default=None)
    p_scroll.add_argument("--y", type=float, default=None)
    p_swipe = in_sub.add_parser("swipe", help="scroll with two fingers, as a touchpad does")
    p_swipe.add_argument("dx", type=float)
    p_swipe.add_argument("dy", type=float, nargs="?", default=0.0)
    p_swipe.add_argument("--ms", type=int, default=200)
    p_swipe.add_argument("--x", type=float, default=None)
    p_swipe.add_argument("--y", type=float, default=None)
    p_swipe.add_argument("--rest", action="store_true", help="leave the fingers down at the end")

    p_scn = sub.add_parser("scenario", help="run a real-pointer scenario (notch, bluetooth-forget, hover-cards, memory, dictation-stack, keyboard-panels, workspace-pills, mission-control) and keep a capture per step")
    p_scn.add_argument("name")
    p_scn.add_argument("--id", default=None, help="use this running sandbox (default: start one and stop it after)")
    p_scn.add_argument("--worktree", default=".")
    p_scn.add_argument("--monitors", default=None, help="screens to start with (default: single; dual for workspace-pills and mission-control)")
    p_scn.add_argument("--output", default=None, help="output to drive (default: the first)")
    p_scn.add_argument("--out", default=None, help="folder for the captures and result.json")
    p_scn.add_argument("--keep", action="store_true", help="leave the sandbox it started running")

    p_self = sub.add_parser("selftest", help="prove the pointer lands where it is sent, on a known-position probe surface per output")
    p_self.add_argument("id")
    p_self.add_argument("--output", default=None, help="only this output (default: every output)")
    p_self.add_argument("--tolerance", type=float, default=POINTER_TOLERANCE_PX, help="largest allowed miss in logical px")

    p_cap = sub.add_parser("capture", help="capture a PNG via grim on the sandbox socket")
    p_cap.add_argument("id")
    p_cap.add_argument("--output", default=None, help="output name (e.g. HEADLESS-1)")
    p_cap.add_argument("--crop", default=None, help="crop geometry WxH+X+Y")
    p_cap.add_argument("--scale", type=float, default=None)
    p_cap.add_argument("--layers", action="store_true", help="include hyprctl layers and clients")
    p_cap.add_argument("--elements", action="store_true", help="include shell IPC state dumps plus layers/clients")
    p_cap.add_argument("--out", default=None, help="destination PNG path")
    p_cap.add_argument("--timeout", type=float, default=5.0)

    p_rec = sub.add_parser("record", help="film a screen region: PNG frames via grim in a loop, as fast as it goes")
    p_rec.add_argument("id")
    p_rec.add_argument("--crop", required=True, help="region WxH+X+Y in global coordinates")
    p_rec.add_argument("--ms", type=int, default=1000, help=f"how long to film (at most {RECORD_MAX_MS})")
    p_rec.add_argument("--out", default=None, help="folder for the frames (NNN-<ms>.png)")

    p_wait = sub.add_parser("wait", help="wait for a layer, window class, log regex, or settled geometry")
    p_wait.add_argument("id")
    grp = p_wait.add_mutually_exclusive_group(required=False)
    grp.add_argument("--layer", default=None)
    grp.add_argument("--class", dest="win_class", default=None)
    grp.add_argument("--log", default=None)
    p_wait.add_argument("--gone", action="store_true")
    p_wait.add_argument("--settled", action="store_true", help="wait until geometry stays unchanged for --settle-ms")
    p_wait.add_argument("--settle-ms", type=int, default=None, help="stable geometry window in ms (50..5000, default 250; implies --settled)")
    p_wait.add_argument("--timeout", type=float, default=5.0, help="maximum wait seconds (<= 120)")

    p_ipc = sub.add_parser("ipc", help="invoke qs ipc against the sandbox shell")
    p_ipc.add_argument("id")
    p_ipc.add_argument("target")
    p_ipc.add_argument("fn")
    p_ipc.add_argument("ipc_args", nargs="*")
    p_ipc.add_argument("--timeout", type=float, default=3.0)

    p_hypr = sub.add_parser("hypr", help="run an allowlisted read-only hyprctl -j query")
    p_hypr.add_argument("id")
    p_hypr.add_argument("query")
    p_hypr.add_argument("arg", nargs="?", default=None)
    p_hypr.add_argument("--timeout", type=float, default=3.0)

    p_logs = sub.add_parser("logs", help="fetch Hyprland, Quickshell, configerrors and blocked shim logs")
    p_logs.add_argument("id")
    p_logs.add_argument("--since-ready", action="store_true")
    p_logs.add_argument("--lines", type=int, default=200)
    p_logs.add_argument("--errors", action="store_true")

    p_stop = sub.add_parser("stop", help="stop one sandbox or --all sandboxes (idempotent)")
    p_stop.add_argument("id", nargs="?", default=None)
    p_stop.add_argument("--all", action="store_true")
    p_stop.add_argument("--worktree", default=None)

    sub.add_parser("doctor", help="check host prerequisites for running sandboxes (exit 2 if unqualified)")

    p_run = sub.add_parser("_run")
    p_run.add_argument("id")

    p_inner = sub.add_parser("_inner")
    p_inner.add_argument("id")
    p_inner.add_argument("worktree")

    return ap


def dispatch(argv=None, env=None):
    env = os.environ if env is None else env
    raw_argv = list(sys.argv[1:] if argv is None else argv)
    if raw_argv and raw_argv[0] == "_run":
        if len(raw_argv) != 2:
            return 64
        return _supervisor_main(raw_argv[1])
    if raw_argv and raw_argv[0] == "_inner":
        if len(raw_argv) != 3:
            return 64
        return _inner_main(raw_argv[1], raw_argv[2])

    ap = build_parser()
    cmd_name = raw_argv[0] if raw_argv and not raw_argv[0].startswith("-") else None
    sid_hint = raw_argv[1] if len(raw_argv) >= 2 and not raw_argv[1].startswith("-") else None
    launch_tail = None
    parse_argv = raw_argv
    if cmd_name in ("launch", "act") and "--" in raw_argv:
        sep = raw_argv.index("--")
        parse_argv = raw_argv[:sep]
        launch_tail = raw_argv[sep + 1 :]
    try:
        args = ap.parse_args(parse_argv)
        if launch_tail is not None:
            args.argv = launch_tail
        if not args.cmd:
            ap.print_help()
            return 0
        cmd_name = args.cmd
        base = sandbox_base_dir(env)

        if args.cmd == "doctor":
            res = run_doctor(env)
            print(json.dumps(res))
            return 0 if res["ok"] else 2

        if args.cmd == "said":
            _, rt_dir, _, _ = load_live_sandbox(base, args.id)
            print(json.dumps({"ok": True, "id": args.id, "cmd": "said", "now": time.time(), "said": orca.heard(rt_dir, args.since), "untrusted": True}))
            return 0

        if args.cmd == "list":
            print(json.dumps({"ok": True, "cmd": "list", "sandboxes": list_sandboxes(base, reap=True)}))
            return 0

        if args.cmd == "start":
            res = cmd_start(args, env=env)
            print(json.dumps(res))
            return 0

        if args.cmd == "stop":
            if not args.all and not args.id:
                raise SandboxError("usage", "stop requires an ID or --all", "kuwai-sandbox-session stop <id> | --all", exit_code=64)
            res = cmd_stop(args, env=env)
            print(json.dumps(res))
            return 0

        if args.cmd == "capture":
            res = cmd_capture(args, env=env)
            print(json.dumps(res))
            return 0

        if args.cmd == "record":
            res = cmd_record(args, env=env)
            print(json.dumps(res))
            return 0

        if args.cmd == "status":
            _, _, state, ctl_sock = load_live_sandbox(base, args.id)
            reply = ctl_request(ctl_sock, {"op": "status"}, timeout=5.0)
            if not reply.get("ok"):
                raise SandboxError(reply.get("code", "status_failed"), reply.get("message", "status failed"))
            reply.update({
                "id": args.id,
                "cmd": "status",
                "worktree": state.get("worktree"),
                "expires_at": state.get("expires_at"),
                "net": state.get("net", False),
            })
            print(json.dumps(reply))
            return 0

        if args.cmd == "hypr":
            _validate_hypr_query(args.query, args.arg)
            _, _, _, ctl_sock = load_live_sandbox(base, args.id)
            reply = ctl_request(ctl_sock, {"op": "hypr", "query": args.query, "arg": args.arg, "timeout": args.timeout}, timeout=args.timeout + 2.0)
            if not reply.get("ok"):
                raise SandboxError(reply.get("code", "hypr_failed"), reply.get("message", "hypr query failed"), reply.get("hint", ""))
            reply.update({"id": args.id, "cmd": "hypr"})
            print(json.dumps(reply))
            return 0

        if args.cmd == "ipc":
            _, _, _, ctl_sock = load_live_sandbox(base, args.id)
            reply = ctl_request(ctl_sock, {"op": "ipc", "target": args.target, "fn": args.fn, "args": args.ipc_args, "timeout": args.timeout}, timeout=args.timeout + 2.0)
            if not reply.get("ok"):
                raise SandboxError(reply.get("code", "ipc_failed"), reply.get("message", "ipc failed"), reply.get("hint", ""))
            reply.update({"id": args.id, "cmd": "ipc"})
            print(json.dumps(reply))
            return 0

        if args.cmd == "input":
            if not args.kind:
                raise SandboxError("usage", "input requires an action (key|text|move|push|click|drag|scroll|swipe)", "kuwai-sandbox-session input --help", exit_code=64)
            _, _, _, ctl_sock = load_live_sandbox(base, args.id)
            req = {"op": "input", "kind": args.kind}
            if args.kind == "key":
                _parse_key_chord(args.chord)
                req.update(chord=args.chord, via=args.via)
            elif args.kind == "text":
                req["text"] = args.text
            elif args.kind == "move":
                req.update(x=args.x, y=args.y)
            elif args.kind == "push":
                req.update(dx=args.dx, dy=args.dy, ms=args.ms, button=args.button)
            elif args.kind == "click":
                if len(args.coords) not in (0, 2):
                    raise SandboxError("usage", "click takes either 0 or 2 coordinates (X Y)", "kuwai-sandbox-session input <id> click [X Y]", exit_code=64)
                req.update(button=args.button, x=args.coords[0] if args.coords else None, y=args.coords[1] if args.coords else None)
            elif args.kind == "drag":
                req.update(x1=args.x1, y1=args.y1, x2=args.x2, y2=args.y2, ms=args.ms, button=args.button)
            elif args.kind == "scroll":
                req.update(dy=args.dy, dx=args.dx, x=args.x, y=args.y)
            elif args.kind == "swipe":
                req.update(dx=args.dx, dy=args.dy, ms=args.ms, x=args.x, y=args.y, rest=args.rest)
            reply = ctl_request(ctl_sock, req, timeout=max(5.0, (req.get("ms", 0) / 1000.0) + 4.0))
            if not reply.get("ok"):
                raise SandboxError(reply.get("code", "input_failed"), reply.get("message", "input failed"), reply.get("hint", ""))
            reply.update({"id": args.id, "cmd": "input"})
            print(json.dumps(reply))
            return 0

        if args.cmd == "scenario":
            import kuwai_sandbox_scenarios as scenarios

            res = scenarios.run(args.name, sid=args.id, monitors=args.monitors, worktree=args.worktree,
                                output=args.output, out_dir=args.out, keep=args.keep)
            res["cmd"] = "scenario"
            print(json.dumps(res))
            return 0 if res.get("ok") else 1

        if args.cmd == "selftest":
            _, _, _, ctl_sock = load_live_sandbox(base, args.id)
            reply = ctl_request(ctl_sock, {"op": "selftest", "output": args.output, "tolerance": args.tolerance}, timeout=60.0)
            reply.update({"id": args.id, "cmd": "selftest"})
            print(json.dumps(reply))
            return 0 if reply.get("ok") else 1

        if args.cmd == "launch":
            argv_to_run = list(args.argv)
            if argv_to_run and argv_to_run[0] == "--":
                argv_to_run = argv_to_run[1:]
            if not argv_to_run:
                raise SandboxError("usage", "launch requires -- COMMAND [ARGS...]", "kuwai-sandbox-session launch <id> -- kitty", exit_code=64)
            timeout_s = validate_timeout(args.timeout, MAX_WAIT_TIMEOUT_S)
            _, _, _, ctl_sock = load_live_sandbox(base, args.id)
            reply = ctl_request(
                ctl_sock,
                {"op": "launch", "argv": argv_to_run, "class": args.app_class, "timeout": timeout_s},
                timeout=timeout_s + 4.0,
            )
            if not reply.get("ok"):
                raise SandboxError(reply.get("code", "launch_failed"), reply.get("message", "launch failed"), reply.get("hint", ""))
            reply.update({"id": args.id, "cmd": "launch"})
            print(json.dumps(reply))
            return 0

        if args.cmd == "act":
            argv_to_run = [a for a in args.argv if a != "--"] if args.argv else []
            timeout_s = validate_timeout(args.timeout, MAX_WAIT_TIMEOUT_S)
            _, _, _, ctl_sock = load_live_sandbox(base, args.id)
            reply = ctl_request(ctl_sock, {"op": "act", "argv": argv_to_run, "stdin": args.stdin, "timeout": timeout_s},
                                timeout=timeout_s + 4.0)
            if not reply.get("ok"):
                raise SandboxError(reply.get("code", "act_failed"), reply.get("message", "kuwai act failed"), reply.get("hint", ""))
            reply.update({"id": args.id, "cmd": "act"})
            print(json.dumps(reply))
            return 0

        if args.cmd == "wait":
            timeout_s = validate_timeout(args.timeout, MAX_WAIT_TIMEOUT_S)
            settled = bool(args.settled or args.settle_ms is not None)
            settle_ms = validate_settle_ms(args.settle_ms if args.settle_ms is not None else DEFAULT_SETTLE_MS) if settled else DEFAULT_SETTLE_MS
            if not (args.layer or args.win_class or args.log or settled):
                raise SandboxError("usage", "wait requires --layer, --class, --log, or --settled", "kuwai-sandbox-session wait <id> --layer kuwai-island --settled", exit_code=64)
            if settled and (args.gone or args.log):
                raise SandboxError("usage", "--settled cannot be combined with --gone or --log", "use --layer/--class or standalone --settled", exit_code=64)
            _, _, _, ctl_sock = load_live_sandbox(base, args.id)
            reply = ctl_request(
                ctl_sock,
                {
                    "op": "wait",
                    "layer": args.layer,
                    "class": args.win_class,
                    "log": args.log,
                    "gone": args.gone,
                    "settled": settled,
                    "settle_ms": settle_ms,
                    "timeout": timeout_s,
                },
                timeout=timeout_s + 3.0,
            )
            if not reply.get("ok"):
                raise SandboxError(reply.get("code", "timeout"), reply.get("message", "wait timed out"), reply.get("hint", ""))
            reply.update({"id": args.id, "cmd": "wait"})
            print(json.dumps(reply))
            return 0

        if args.cmd == "logs":
            _, _, _, ctl_sock = load_live_sandbox(base, args.id)
            reply = ctl_request(
                ctl_sock,
                {"op": "logs", "since_ready": args.since_ready, "lines": args.lines, "errors": args.errors},
                timeout=5.0,
            )
            if not reply.get("ok"):
                raise SandboxError(reply.get("code", "logs_failed"), reply.get("message", "logs failed"))
            reply.update({"id": args.id, "cmd": "logs"})
            print(json.dumps(reply))
            return 0

        raise SandboxError("usage", f"unknown command: {args.cmd}", "kuwai-sandbox-session --help", exit_code=64)
    except SandboxError as exc:
        err_obj = {"code": exc.code, "message": exc.message}
        if exc.hint:
            err_obj["hint"] = exc.hint
        if exc.extra:
            err_obj.update(exc.extra)
        payload = {"ok": False, "id": sid_hint, "cmd": cmd_name, "error": err_obj}
        print(json.dumps(payload))
        return exc.exit_code
    except (OSError, ValueError, KeyError, subprocess.SubprocessError, ImportError) as exc:
        print(json.dumps({"ok": False, "id": sid_hint, "cmd": cmd_name, "error": {"code": "internal_error", "message": f"{type(exc).__name__}: {exc}"}}))
        return 1


if __name__ == "__main__":
    raise SystemExit(dispatch())
