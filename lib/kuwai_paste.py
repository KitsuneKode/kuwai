"""Ctrl+V (Ctrl+Shift+V in a terminal) into the focused window, in the seat's own keymap.

wtype uploads a keymap of its own for every run: the focused app switches to
it, and an XWayland app or a non-US layout (Dvorak, Colemak, Russian,
Japanese, a custom `kb_file`) can end up reading the wrong key, or keep the
wrong keymap after. This compiles the keymap Hyprland gives the main
keyboard (its rules, model, layout, variant and options, or its `kb_file`),
uploads that same keymap through zwp_virtual_keyboard_v1, and presses the key
that makes `v` in it:

  - in the active layout when that layout has a `v` (Dvorak's is the full
    stop key; Colemak, AZERTY and QWERTZ keep it where US has it);
  - otherwise in the first layout that has one, switching the group for the
    one keypress (`us,ru` with Russian active pastes with the Latin `v`);
  - with no `v` anywhere, the key where US has it.

The modifiers are this keymap's own Control and Shift. Without the protocol
it asks Hyprland (`hl.dsp.send_shortcut`, which uses the real keyboard's
keymap), then wtype; with none of them it exits 5 and the text stays on the
clipboard. It never reads WAYLAND_DISPLAY when the caller gives a socket, and
never guesses a socket the session didn't name.
"""
from __future__ import annotations

import ctypes
import json
import os
import re
import socket
import struct
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
import kuwai_vinput  # noqa: E402

TERMINAL = re.compile(
    r"kitty|ghostty|foot|alacritty|wezterm|konsole|terminal|terminator|tilix|"
    r"^drop-term$|^float-term$|^kuwai-console$|^kuwai-edit$|^kuwai-monitor$",
    re.I,
)
EVDEV_OFFSET = 8
KEY_V = 47
NO_KEY = 0xFFFFFFFF
ADDRESS = re.compile(r"^0x[0-9a-fA-F]{1,16}$")
EXIT_NO_KEYS = 5


def wants_shift(window_class):
    """Terminals paste with Ctrl+Shift+V; everything else with Ctrl+V."""
    return bool(TERMINAL.search(window_class or ""))


def main_keyboard(devices):
    """The keyboard whose keymap the seat uses: Hyprland's `main` one."""
    kbs = [k for k in (devices or {}).get("keyboards", []) if isinstance(k, dict)]
    if not kbs:
        return {}
    main = next((k for k in kbs if k.get("main")), None)
    if main is None:
        real = [k for k in kbs if "virtual" not in str(k.get("name", "")).lower()]
        main = (real or kbs)[-1]
    return main


def rule_names(kb):
    names = {f: str(kb.get(f) or "") for f in ("rules", "model", "layout", "variant", "options")}
    if not names["layout"]:
        names["layout"] = "us"
    try:
        group = int(kb.get("active_layout_index") or 0)
    except (TypeError, ValueError):
        group = 0
    return names, max(0, group)


class KeymapError(RuntimeError):
    pass


class _Names(ctypes.Structure):
    _fields_ = [(f, ctypes.c_char_p) for f in ("rules", "model", "layout", "variant", "options")]


def load_xkbcommon():
    """By its own name first: asking the linker's cache for it starts a program."""
    try:
        return ctypes.CDLL("libxkbcommon.so.0")
    except OSError:
        from ctypes.util import find_library
        path = find_library("xkbcommon")
        if not path:
            raise KeymapError("libxkbcommon is not installed") from None
        return ctypes.CDLL(path)


class Xkb:
    """The few libxkbcommon calls this needs, through ctypes."""

    def __init__(self, lib=None):
        x = ctypes.CDLL(lib) if lib else load_xkbcommon()
        p, u32, i = ctypes.c_void_p, ctypes.c_uint32, ctypes.c_int
        for name, res, args in (
            ("xkb_context_new", p, [i]),
            ("xkb_context_unref", None, [p]),
            ("xkb_keymap_new_from_names", p, [p, ctypes.POINTER(_Names), i]),
            ("xkb_keymap_new_from_string", p, [p, ctypes.c_char_p, i, i]),
            ("xkb_keymap_unref", None, [p]),
            ("xkb_keymap_get_as_string", p, [p, i]),
            ("xkb_keymap_min_keycode", u32, [p]),
            ("xkb_keymap_max_keycode", u32, [p]),
            ("xkb_keymap_num_layouts", u32, [p]),
            ("xkb_keymap_num_layouts_for_key", u32, [p, u32]),
            ("xkb_keymap_key_get_syms_by_level", i, [p, u32, u32, u32, ctypes.POINTER(ctypes.POINTER(u32))]),
            ("xkb_keymap_mod_get_index", u32, [p, ctypes.c_char_p]),
            ("xkb_keysym_from_name", u32, [ctypes.c_char_p, i]),
        ):
            fn = getattr(x, name)
            fn.restype, fn.argtypes = res, args
        self.x = x
        libc = ctypes.CDLL(None)
        libc.free.argtypes = [p]
        self.free = libc.free

    def keymap(self, names=None, text=None):
        ctx = self.x.xkb_context_new(0)
        if not ctx:
            raise KeymapError("no xkb context")
        try:
            if text is not None:
                km = self.x.xkb_keymap_new_from_string(ctx, text.encode(), 1, 0)
            else:
                n = _Names(*[(names.get(f) or "").encode() or None for f in ("rules", "model", "layout", "variant", "options")])
                km = self.x.xkb_keymap_new_from_names(ctx, ctypes.byref(n), 0)
            if not km:
                raise KeymapError("the keyboard layout did not compile")
            return Keymap(self, km)
        finally:
            self.x.xkb_context_unref(ctx)


class Keymap:
    def __init__(self, xkb, km):
        self.xkb, self.km = xkb, km

    def close(self):
        if self.km:
            self.xkb.x.xkb_keymap_unref(self.km)
            self.km = None

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.close()

    def text(self):
        ptr = self.xkb.x.xkb_keymap_get_as_string(self.km, 1)
        if not ptr:
            raise KeymapError("the keymap could not be written out")
        try:
            return ctypes.string_at(ptr).decode("utf-8")
        finally:
            self.xkb.free(ptr)

    def keysym(self, name):
        return self.xkb.x.xkb_keysym_from_name(name.encode(), 0)

    def layouts(self):
        return self.xkb.x.xkb_keymap_num_layouts(self.km)

    def keycodes(self):
        return range(self.xkb.x.xkb_keymap_min_keycode(self.km), self.xkb.x.xkb_keymap_max_keycode(self.km) + 1)

    def syms(self, keycode, layout, level=0):
        n = self.xkb.x.xkb_keymap_num_layouts_for_key(self.km, keycode)
        if n == 0 or layout >= n:
            return ()
        arr = ctypes.POINTER(ctypes.c_uint32)()
        count = self.xkb.x.xkb_keymap_key_get_syms_by_level(self.km, keycode, layout, level, ctypes.byref(arr))
        return tuple(arr[i] for i in range(max(0, count)))

    def mod_mask(self, name):
        idx = self.xkb.x.xkb_keymap_mod_get_index(self.km, name.encode())
        return 0 if idx == NO_KEY or idx >= 32 else 1 << idx


def find_key(keymap, sym, group):
    """(evdev keycode, group) of the key that makes `sym` at level one."""
    layouts = max(1, keymap.layouts())
    group = group if group < layouts else 0
    for g in [group] + [g for g in range(layouts) if g != group]:
        for kc in keymap.keycodes():
            if sym in keymap.syms(kc, g):
                return kc - EVDEV_OFFSET, g
    return KEY_V, group


def plan(keymap, group, shift, caps=False, num=False):
    key, g = find_key(keymap, keymap.keysym("v"), group)
    mods = keymap.mod_mask("Control") | (keymap.mod_mask("Shift") if shift else 0)
    locked = (keymap.mod_mask("Lock") if caps else 0) | (keymap.mod_mask("Mod2") if num else 0)
    return {"key": key, "group": g, "mods": mods, "locked": locked}


def hyprland_socket(env=None):
    env = os.environ if env is None else env
    rt, sig = env.get("XDG_RUNTIME_DIR", ""), env.get("HYPRLAND_INSTANCE_SIGNATURE", "")
    return os.path.join(rt, "hypr", sig, ".socket.sock") if rt and sig and "/" not in sig else None


def ask_hyprland(args, timeout):
    """What hyprctl prints, from Hyprland's own socket; None when it isn't there."""
    path = hyprland_socket()
    if not path:
        return None
    words = " ".join(a for a in args if a != "-j")
    try:
        with socket.socket(socket.AF_UNIX) as sock:
            sock.settimeout(timeout)
            sock.connect(path)
            sock.sendall((("j/" if "-j" in args else "/") + words).encode())
            parts = []
            while part := sock.recv(65536):
                parts.append(part)
    except (ConnectionError, FileNotFoundError):
        return None
    except OSError:
        return ""
    return b"".join(parts).decode("utf-8", "replace")


def hyprctl(*args, timeout=2.0):
    said = ask_hyprland(args, timeout)
    if said is not None:
        return said or None
    import subprocess
    try:
        r = subprocess.run(["hyprctl", *args], capture_output=True, text=True, timeout=timeout)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return r.stdout if r.returncode == 0 else None


def seat_keymap(xkb, kb, kb_file):
    """The main keyboard's keymap, and its active group."""
    names, group = rule_names(kb)
    if kb_file:
        try:
            with open(os.path.expanduser(kb_file), encoding="utf-8") as f:
                return xkb.keymap(text=f.read(1 << 20)), group
        except (OSError, KeymapError, UnicodeDecodeError):
            pass
    return xkb.keymap(names=names), group


def kb_file_option(raw):
    try:
        v = json.loads(raw or "{}").get("str", "")
    except (ValueError, AttributeError):
        return ""
    return "" if not v or v == "[[EMPTY]]" else v


class SeatKeyboard(kuwai_vinput.VirtualKeyboard):
    def press(self, key, mods, group, locked=0, hold_s=0.008):
        t = kuwai_vinput._now_ms()
        msg = kuwai_vinput._wl_msg
        self.sock.sendall(
            msg(self.vp_id, 2, struct.pack("<IIII", mods, 0, locked, group))
            + msg(self.vp_id, 1, struct.pack("<III", t, key, 1))
        )
        self._roundtrip()
        time.sleep(hold_s)
        self.sock.sendall(
            msg(self.vp_id, 1, struct.pack("<III", kuwai_vinput._now_ms(), key, 0))
            + msg(self.vp_id, 2, struct.pack("<IIII", 0, 0, locked, group))
        )
        self._roundtrip()


def wayland_socket(env):
    name = env.get("WAYLAND_DISPLAY", "")
    if not name:
        return None
    if name.startswith("/"):
        return name
    rt = env.get("XDG_RUNTIME_DIR", "")
    return os.path.join(rt, name) if rt else None


def send_virtual(sock_path, keymap_text, p):
    with SeatKeyboard(sock_path, timeout=2.0, keymap=keymap_text) as kb:
        kb.press(p["key"], p["mods"], p["group"], p["locked"])


def send_hyprland(shift, address):
    mods = "CTRL SHIFT" if shift else "CTRL"
    win = f', window = "address:{address}"' if address and ADDRESS.match(address) else ""
    out = hyprctl("dispatch", 'hl.dsp.send_shortcut({ mods = "%s", key = "V"%s })' % (mods, win))
    return out is not None and out.strip().startswith("ok")


def send_wtype(shift):
    import shutil
    import subprocess
    if not shutil.which("wtype"):
        return False
    cmd = ["wtype", "-M", "ctrl"] + (["-M", "shift"] if shift else []) + ["-k", "v"] + (["-m", "shift"] if shift else []) + ["-m", "ctrl"]
    try:
        return subprocess.run(cmd, capture_output=True, timeout=3.0).returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


def still_focused(address):
    if not address or not ADDRESS.fullmatch(address):
        return True
    try:
        active = json.loads(hyprctl("activewindow", "-j") or "{}")
    except ValueError:
        return False
    return isinstance(active, dict) and active.get("address") == address


def paste(window_class="", shift=None, address="", env=None, xkb_factory=Xkb, dry=False):
    env = os.environ if env is None else env
    shift = wants_shift(window_class) if shift is None else shift
    report = {"shift": shift}
    sock_path = wayland_socket(env)
    try:
        xkb = xkb_factory()
        kb = main_keyboard(json.loads(hyprctl("devices", "-j") or "{}"))
        keymap, group = seat_keymap(xkb, kb, kb_file_option(hyprctl("getoption", "input:kb_file", "-j")))
        with keymap:
            p = plan(keymap, group, shift, bool(kb.get("capsLock")), bool(kb.get("numLock")))
            text = keymap.text()
        report.update(p)
    except (KeymapError, OSError, ValueError):
        p, text = None, None
    if dry:
        return 0, {**report, "via": "plan"}
    if not still_focused(address):
        return EXIT_NO_KEYS, {**report, "via": None}
    if p is not None and sock_path:
        try:
            send_virtual(sock_path, text, p)
            return 0, {**report, "via": "virtual-keyboard"}
        except (OSError, kuwai_vinput.VirtualPointerError, socket.timeout):
            pass
    if send_hyprland(shift, address):
        return 0, {**report, "via": "hyprland"}
    if still_focused(address) and send_wtype(shift):
        return 0, {**report, "via": "wtype"}
    return EXIT_NO_KEYS, {**report, "via": None}


def quick_args(argv):
    """`--class=C --address=A`, as kuwai-clip calls it; None for anything else."""
    got = {}
    for arg in argv:
        name, eq, value = arg.partition("=")
        if not eq or name not in ("--class", "--address") or name in got:
            return None
        got[name] = value
    return got


def main(argv=None):
    quick = quick_args(sys.argv[1:] if argv is None else argv)
    if quick is not None:
        code, report = paste(quick.get("--class", ""), None, quick.get("--address", ""))
        print(json.dumps(report))
        return code
    import argparse
    ap = argparse.ArgumentParser(prog="kuwai-paste", description=__doc__.split("\n\n")[0])
    ap.add_argument("--class", dest="window_class", default="", help="the focused window's class (terminals get Ctrl+Shift+V)")
    ap.add_argument("--address", default="", help="the focused window's address (for Hyprland's fallback)")
    g = ap.add_mutually_exclusive_group()
    g.add_argument("--shift", dest="shift", action="store_true", default=None, help="Ctrl+Shift+V whatever the class")
    g.add_argument("--no-shift", dest="shift", action="store_false", help="Ctrl+V whatever the class")
    ap.add_argument("--dry-run", action="store_true", help="print the key and modifiers, send nothing")
    a = ap.parse_args(argv)
    code, report = paste(a.window_class, a.shift, a.address, dry=a.dry_run)
    print(json.dumps(report))
    return code


if __name__ == "__main__":
    sys.exit(main())
