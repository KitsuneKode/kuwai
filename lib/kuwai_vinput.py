#!/usr/bin/env python3
"""Pure-Python Wayland virtual pointer client (zwlr_virtual_pointer_v1).

Connects only to an explicit Wayland Unix socket path passed by the caller and
never reads WAYLAND_DISPLAY or XDG_RUNTIME_DIR from the environment. Supports
absolute pointer movement, clicks, timed drags with realistic frame pacing, and
wheel scroll events without requiring any third-party Python bindings.

A virtual pointer is a seat device: while one exists the seat has a pointer,
and when the last one goes the seat loses it and every client drops its
wl_pointer. A session that is driven over many commands keeps one SeatPointer
for its whole life, so clients see one mouse that stays plugged in instead of
a new one per command (whose first motion reaches a client before it has a
wl_pointer again, and Hyprland then enters it at -1,-1). The keyboard is the
same (zwp_virtual_keyboard_v1, SeatKeyboard): Hyprland 0.57 moves keyboard
focus only while the seat has a keyboard, so a panel that asked for it then
never got it and typing went to the window under it.
"""
import json
import os
import re
import shutil
import socket
import struct
import sys
import threading
import time

BUTTON_CODES = {
    "left": 0x110,
    "right": 0x111,
    "middle": 0x112,
    "side": 0x113,
    "extra": 0x114,
}


class VirtualPointerError(RuntimeError):
    pass


def _wl_str(text):
    raw = text.encode("utf-8") + b"\x00"
    return struct.pack("<I", len(raw)) + raw + (b"\x00" * ((-len(raw)) & 3))


def _wl_msg(obj_id, opcode, payload=b""):
    return struct.pack("<IHH", obj_id, opcode, 8 + len(payload)) + payload


def _wl_fixed(value):
    return int(round(float(value) * 256.0))


def _now_ms():
    return int(time.monotonic() * 1000) & 0xFFFFFFFF


ABS_UNITS = 1000


def abs_units(value, extent):
    """Encode a logical coordinate for motion_absolute so it lands on that pixel.

    Hyprland maps value / extent onto the layout's logical box. Integer pixels
    over the plain extent come back as 186.99999 and floor to the pixel before;
    thousandths plus one put the pointer 0.001 px past the pixel's edge, which
    floors to it and is below wl_fixed's 1/256 when a client reads it.
    """
    span = max(1, int(round(float(extent) * ABS_UNITS)))
    pos = int(round(float(value) * ABS_UNITS)) + 1
    return max(0, min(pos, span)), span


class _WaylandClient:
    destroy_opcode = 0

    def __init__(self, socket_path, timeout=3.0):
        self.socket_path = str(socket_path)
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.settimeout(timeout)
        self.sock.connect(self.socket_path)
        self.buf = b""
        self.next_id = 3
        self.globals = {}
        self.vp_id = None
        try:
            self._init_protocol()
        except BaseException:
            self.sock.close()
            raise

    def close(self):
        try:
            if self.vp_id is not None:
                self.sock.sendall(_wl_msg(self.vp_id, self.destroy_opcode, b""))
        except OSError:
            pass
        try:
            self.sock.close()
        except OSError:
            pass

    def __enter__(self):
        return self

    def __exit__(self, *_exc):
        self.close()

    def _alloc_id(self):
        oid = self.next_id
        self.next_id += 1
        return oid

    def _roundtrip(self):
        cb_id = self._alloc_id()
        self.sock.sendall(_wl_msg(1, 0, struct.pack("<I", cb_id)))
        while True:
            while len(self.buf) >= 8:
                oid, op, size = struct.unpack_from("<IHH", self.buf, 0)
                if size < 8 or len(self.buf) < size:
                    break
                payload = self.buf[8:size]
                self.buf = self.buf[size:]
                if oid == 1 and op == 0:
                    err_oid, err_code = struct.unpack_from("<II", payload, 0)
                    (slen,) = struct.unpack_from("<I", payload, 8)
                    msg = payload[12 : 12 + slen - 1].decode("utf-8", "replace")
                    raise VirtualPointerError(f"wl_display error ({err_oid}/{err_code}): {msg}")
                if oid == 2 and op == 0:
                    (name,) = struct.unpack_from("<I", payload, 0)
                    (slen,) = struct.unpack_from("<I", payload, 4)
                    iface = payload[8 : 8 + slen - 1].decode("utf-8", "replace")
                    off = 8 + ((slen + 3) & ~3)
                    (ver,) = struct.unpack_from("<I", payload, off)
                    self.globals[iface] = (name, ver)
                if oid == cb_id and op == 0:
                    return
            chunk = self.sock.recv(65536)
            if not chunk:
                raise VirtualPointerError("Wayland socket closed during roundtrip")
            self.buf += chunk

    def _bind(self, iface, version):
        if iface not in self.globals:
            raise VirtualPointerError(f"compositor does not advertise {iface}")
        name, ver = self.globals[iface]
        oid = self._alloc_id()
        self.sock.sendall(_wl_msg(2, 0, struct.pack("<I", name) + _wl_str(iface) + struct.pack("<II", min(ver, version), oid)))
        return oid


class VirtualPointer(_WaylandClient):
    destroy_opcode = 8

    def _init_protocol(self):
        self.sock.sendall(_wl_msg(1, 1, struct.pack("<I", 2)))
        self._roundtrip()
        if "zwlr_virtual_pointer_manager_v1" not in self.globals:
            raise VirtualPointerError("compositor does not advertise zwlr_virtual_pointer_manager_v1")
        vp_name, vp_ver = self.globals["zwlr_virtual_pointer_manager_v1"]
        mgr_id = self._alloc_id()
        self.vp_id = self._alloc_id()
        out = (
            _wl_msg(
                2,
                0,
                struct.pack("<I", vp_name)
                + _wl_str("zwlr_virtual_pointer_manager_v1")
                + struct.pack("<II", min(vp_ver, 2), mgr_id),
            )
            + _wl_msg(mgr_id, 0, struct.pack("<II", 0, self.vp_id))
        )
        self.sock.sendall(out)
        self._roundtrip()

    def move_abs(self, x, y, extent_w, extent_h):
        xi, ew = abs_units(x, extent_w)
        yi, eh = abs_units(y, extent_h)
        self.sock.sendall(
            _wl_msg(self.vp_id, 1, struct.pack("<IIIII", _now_ms(), xi, yi, ew, eh))
            + _wl_msg(self.vp_id, 4, b"")
        )
        self._roundtrip()

    def push(self, dx, dy=0.0, duration_ms=200, button_name=None, stop=None):
        n = max(1, min(960, int(duration_ms) // 4))
        if button_name:
            self.button(button_name, True)
        start = time.monotonic()
        for i in range(1, n + 1):
            delay = start + (duration_ms / 1000.0) * (i / n) - time.monotonic()
            if delay > 0:
                time.sleep(delay)
            if stop and stop():
                break
            self.sock.sendall(
                _wl_msg(self.vp_id, 0, struct.pack("<Iii", _now_ms(), _wl_fixed(dx / n), _wl_fixed(dy / n)))
                + _wl_msg(self.vp_id, 4, b"")
            )
            self._roundtrip()
        if button_name:
            self.button(button_name, False)
        return n

    def button(self, button_name, pressed):
        code = BUTTON_CODES.get(button_name)
        if code is None:
            raise VirtualPointerError(f"unknown pointer button: {button_name}")
        state = 1 if pressed else 0
        self.sock.sendall(
            _wl_msg(self.vp_id, 2, struct.pack("<III", _now_ms(), code, state))
            + _wl_msg(self.vp_id, 4, b"")
        )
        self._roundtrip()

    def click(self, x, y, extent_w, extent_h, button_name="left", hold_ms=25):
        if x is not None and y is not None:
            self.move_abs(x, y, extent_w, extent_h)
        self.button(button_name, True)
        if hold_ms > 0:
            time.sleep(hold_ms / 1000.0)
        self.button(button_name, False)

    def drag(self, x1, y1, x2, y2, extent_w, extent_h, duration_ms=300, button_name="left", steps=None, stop=None):
        duration_ms = max(16, int(duration_ms))
        n = int(steps) if steps is not None else max(4, min(60, duration_ms // 16))
        self.move_abs(x1, y1, extent_w, extent_h)
        self.button(button_name, True)
        start = time.monotonic()
        for i in range(1, n + 1):
            target = start + (duration_ms / 1000.0) * (i / n)
            delay = target - time.monotonic()
            if delay > 0:
                time.sleep(delay)
            if stop and stop():
                break
            frac = i / n
            cx = x1 + (x2 - x1) * frac
            cy = y1 + (y2 - y1) * frac
            self.move_abs(cx, cy, extent_w, extent_h)
        self.button(button_name, False)
        return n

    def scroll(self, dy, dx=0.0, x=None, y=None, extent_w=1920, extent_h=1080):
        if x is not None and y is not None:
            self.move_abs(x, y, extent_w, extent_h)
        t = _now_ms()
        out = b""
        if dy:
            discrete = 1 if dy > 0 else -1
            out += _wl_msg(self.vp_id, 7, struct.pack("<IIii", t, 0, _wl_fixed(dy), discrete)) + _wl_msg(self.vp_id, 5, struct.pack("<I", 0))
        if dx:
            discrete = 1 if dx > 0 else -1
            out += _wl_msg(self.vp_id, 7, struct.pack("<IIii", t, 1, _wl_fixed(dx), discrete)) + _wl_msg(self.vp_id, 5, struct.pack("<I", 0))
        out += _wl_msg(self.vp_id, 4, b"")
        self.sock.sendall(out)
        self._roundtrip()

    def swipe(self, dx, dy=0.0, duration_ms=200, x=None, y=None, extent_w=1920, extent_h=1080, lift=True):
        if x is not None and y is not None:
            self.move_abs(x, y, extent_w, extent_h)
        n = max(2, min(240, int(duration_ms) // 8))
        finger = _wl_msg(self.vp_id, 5, struct.pack("<I", 1))
        axes = [(axis, by / n) for axis, by in ((0, dy), (1, dx)) if by]
        start = time.monotonic()
        for i in range(1, n + 1):
            delay = start + (duration_ms / 1000.0) * (i / n) - time.monotonic()
            if delay > 0:
                time.sleep(delay)
            t = _now_ms()
            moves = b"".join(_wl_msg(self.vp_id, 3, struct.pack("<IIi", t, axis, _wl_fixed(by))) + finger for axis, by in axes)
            self.sock.sendall(moves + _wl_msg(self.vp_id, 4, b""))
            self._roundtrip()
        if lift:
            t = _now_ms()
            stops = b"".join(_wl_msg(self.vp_id, 6, struct.pack("<II", t, axis)) + finger for axis, _ in axes)
            self.sock.sendall(stops + _wl_msg(self.vp_id, 4, b""))
            self._roundtrip()
        return n


KEYMAP_FORMAT_XKB_V1 = 1


def us_keymap():
    import shutil
    import subprocess
    return subprocess.run([shutil.which("xkbcli") or "/usr/bin/xkbcli", "compile-keymap", "--layout", "us"], capture_output=True, text=True, timeout=5.0, check=True).stdout


class VirtualKeyboard(_WaylandClient):
    destroy_opcode = 3

    def __init__(self, socket_path, timeout=3.0, keymap=None):
        self.keymap = keymap
        super().__init__(socket_path, timeout=timeout)

    def _init_protocol(self):
        self.sock.sendall(_wl_msg(1, 1, struct.pack("<I", 2)))
        self._roundtrip()
        seat = self._bind("wl_seat", 1)
        mgr = self._bind("zwp_virtual_keyboard_manager_v1", 1)
        self.vp_id = self._alloc_id()
        self.sock.sendall(_wl_msg(mgr, 0, struct.pack("<II", seat, self.vp_id)))
        raw = (self.keymap if self.keymap is not None else us_keymap()).encode("utf-8") + b"\x00"
        fd = os.memfd_create("kuwai-keymap", os.MFD_CLOEXEC)
        try:
            os.write(fd, raw)
            socket.send_fds(self.sock, [_wl_msg(self.vp_id, 0, struct.pack("<II", KEYMAP_FORMAT_XKB_V1, len(raw)))], [fd])
        finally:
            os.close(fd)
        self._roundtrip()

    def tap(self, key):
        now = _now_ms()
        pair = b"".join(_wl_msg(self.vp_id, 1, struct.pack("<III", now, key, state)) for state in (1, 0))
        self.sock.sendall(pair)
        self._roundtrip()


def text_keymap(chars):
    codes = {char: 30 + i for i, char in enumerate(dict.fromkeys(chars))}
    if not codes or len(codes) > 200:
        raise ValueError("a text keymap needs 1 to 200 symbols")
    special = {"\n": "Return", "\r": "Return", "\t": "Tab", "\b": "BackSpace", "\x1b": "Escape"}
    names = " ".join(f"<K{k}> = {k + 8};" for k in codes.values())
    keys = []
    for char, k in codes.items():
        symbol = special.get(char, f"U{ord(char):04X}")
        keys.append(f"key <K{k}> {{ repeat=no, [ {symbol} ] }};")
    return codes, ('xkb_keymap { xkb_keycodes "kuwai" { minimum=8; maximum=255; ' + names +
                   ' }; xkb_types "kuwai" { include "complete" }; xkb_compatibility "kuwai" {}; '
                   'xkb_symbols "kuwai" { ' + " ".join(keys) + ' }; };')


def type_in_jail(socket_path, text, interrupted, timeout):
    """Cancel only between complete taps. Losing the keyboard halfway through a key leaves some clients repeating it."""
    if not os.environ.get("KUWAI_SANDBOX_SESSION") or os.environ.get("XDG_RUNTIME_DIR") != "/run/k" or not re.fullmatch(r"/run/k/wayland-[0-9]+", socket_path):
        raise VirtualPointerError("expected a private display")
    until = time.monotonic() + timeout
    while text:
        if interrupted():
            return False
        unique = set()
        for i, c in enumerate(text):
            unique.add(c)
            if len(unique) > 200:
                break
        else:
            i = len(text)
        part, text = text[:i], text[i:]
        codes, keymap = text_keymap(part)
        with VirtualKeyboard(socket_path, keymap=keymap) as keyboard:
            for char in part:
                if interrupted():
                    return False
                if time.monotonic() >= until:
                    raise TimeoutError("private keyboard timed out")
                keyboard.tap(codes[char])
                time.sleep(.001)
    return not interrupted()


class SeatKeyboard:
    def __init__(self, socket_path, timeout=3.0):
        self.socket_path = str(socket_path)
        self.timeout = timeout
        self.lock = threading.Lock()
        self.kb = None

    def plug(self):
        with self.lock:
            if self.kb is not None:
                try:
                    self.kb._roundtrip()
                    return self.kb
                except (OSError, VirtualPointerError):
                    self.kb.close()
                    self.kb = None
            self.kb = VirtualKeyboard(self.socket_path, timeout=self.timeout)
            return self.kb

    def close(self):
        with self.lock:
            if self.kb is not None:
                self.kb.close()
                self.kb = None


class SeatPointer:
    """One virtual pointer shared by every command of a session.

    Commands may arrive on several threads; the lock keeps one gesture (a
    click's press and release, a drag's frames) whole. A broken connection is
    reopened once.
    """

    def __init__(self, socket_path, timeout=3.0):
        self.socket_path = str(socket_path)
        self.timeout = timeout
        self.lock = threading.Lock()
        self.vp = None

    def _drop(self):
        if self.vp is not None:
            self.vp.close()
            self.vp = None

    def plug(self):
        with self.lock:
            if self.vp is None:
                self.vp = VirtualPointer(self.socket_path, timeout=self.timeout)

    def run(self, action):
        with self.lock:
            for attempt in (0, 1):
                try:
                    if self.vp is None:
                        self.vp = VirtualPointer(self.socket_path, timeout=self.timeout)
                    return action(self.vp)
                except (OSError, VirtualPointerError):
                    self._drop()
                    if attempt:
                        raise
        return None

    def close(self):
        with self.lock:
            self._drop()


def main(argv=None):
    import argparse
    ap = argparse.ArgumentParser(description="Virtual pointer helper over explicit Wayland socket.")
    ap.add_argument("--socket", required=True)
    ap.add_argument("--extent-w", type=int, default=1920)
    ap.add_argument("--extent-h", type=int, default=1080)
    sub = ap.add_subparsers(dest="op", required=True)

    p_move = sub.add_parser("move")
    p_move.add_argument("x", type=float)
    p_move.add_argument("y", type=float)

    p_click = sub.add_parser("click")
    p_click.add_argument("--x", type=float, default=None)
    p_click.add_argument("--y", type=float, default=None)
    p_click.add_argument("--button", choices=sorted(BUTTON_CODES), default="left")

    p_drag = sub.add_parser("drag")
    p_drag.add_argument("x1", type=float)
    p_drag.add_argument("y1", type=float)
    p_drag.add_argument("x2", type=float)
    p_drag.add_argument("y2", type=float)
    p_drag.add_argument("--ms", type=int, default=300)
    p_drag.add_argument("--button", choices=sorted(BUTTON_CODES), default="left")
    p_drag.add_argument("--steps", type=int, default=None)

    p_scroll = sub.add_parser("scroll")
    p_scroll.add_argument("dy", type=float)
    p_scroll.add_argument("--dx", type=float, default=0.0)
    p_scroll.add_argument("--x", type=float, default=None)
    p_scroll.add_argument("--y", type=float, default=None)

    args = ap.parse_args(argv)
    t0 = time.monotonic()
    try:
        with VirtualPointer(args.socket) as vp:
            extra = {}
            if args.op == "move":
                vp.move_abs(args.x, args.y, args.extent_w, args.extent_h)
            elif args.op == "click":
                vp.click(args.x, args.y, args.extent_w, args.extent_h, button_name=args.button)
            elif args.op == "drag":
                steps = vp.drag(
                    args.x1,
                    args.y1,
                    args.x2,
                    args.y2,
                    args.extent_w,
                    args.extent_h,
                    duration_ms=args.ms,
                    button_name=args.button,
                    steps=args.steps,
                )
                extra["steps"] = steps
            elif args.op == "scroll":
                vp.scroll(args.dy, dx=args.dx, x=args.x, y=args.y, extent_w=args.extent_w, extent_h=args.extent_h)
        print(json.dumps({"ok": True, "via": "virtual-pointer", "ms": round((time.monotonic() - t0) * 1000), **extra}))
        return 0
    except (OSError, VirtualPointerError) as exc:
        print(json.dumps({"ok": False, "error": str(exc)}))
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
