"""The sandbox keyboard: one seat device, plugged in for the sandbox's life.

Hyprland 0.57 moves keyboard focus only while the seat has a keyboard. With a
wtype keyboard per command, a panel opened between commands asked for the
keyboard and never got it, and typing went to the window under it.
"""
import os
import socket
import struct
import sys
import threading
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_sandbox_scenarios as scenarios  # noqa: E402
import kuwai_vinput as vinput  # noqa: E402

KEYMAP = "xkb_keymap { xkb_keycodes { }; };"


def _global(name, iface, version):
    raw = iface.encode() + b"\x00"
    body = struct.pack("<I", name) + struct.pack("<I", len(raw)) + raw + b"\x00" * ((-len(raw)) & 3) + struct.pack("<I", version)
    return struct.pack("<IHH", 2, 0, 8 + len(body)) + body


class FakeCompositor(threading.Thread):
    def __init__(self, path):
        super().__init__(daemon=True)
        self.srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.srv.bind(path)
        self.srv.listen(1)
        self.requests = []
        self.keymap = None
        self.done = threading.Event()

    def run(self):
        conn, _ = self.srv.accept()
        buf = b""
        while not self.done.is_set():
            data, fds, _flags, _addr = socket.recv_fds(conn, 65536, 4)
            for fd in fds:
                os.lseek(fd, 0, os.SEEK_SET)
                self.keymap = os.read(fd, 1 << 16)
                os.close(fd)
            if not data:
                break
            buf += data
            while len(buf) >= 8:
                oid, op, size = struct.unpack_from("<IHH", buf, 0)
                if len(buf) < size:
                    break
                payload, buf = buf[8:size], buf[size:]
                self.requests.append((oid, op, payload))
                if oid == 1 and op == 1:
                    conn.sendall(_global(1, "wl_seat", 9) + _global(2, "zwp_virtual_keyboard_manager_v1", 1))
                if oid == 1 and op == 0:
                    (cb,) = struct.unpack_from("<I", payload, 0)
                    conn.sendall(struct.pack("<IHHI", cb, 0, 12, 0))
        conn.close()


def test_virtual_keyboard_creates_one_device_with_its_keymap(tmp_path):
    path = str(tmp_path / "wl")
    comp = FakeCompositor(path)
    comp.start()
    kb = vinput.VirtualKeyboard(path, keymap=KEYMAP)
    binds = [p for oid, op, p in comp.requests if oid == 2 and op == 0]
    assert any(b"wl_seat" in p for p in binds) and any(b"zwp_virtual_keyboard_manager_v1" in p for p in binds)
    create = [(oid, p) for oid, op, p in comp.requests if op == 0 and oid not in (1, 2) and len(p) == 8]
    assert create, comp.requests
    seat_id, kb_id = struct.unpack("<II", create[0][1])
    assert kb_id == kb.vp_id and seat_id != kb_id
    keymap_req = [p for oid, op, p in comp.requests if oid == kb.vp_id and op == 0]
    fmt, size = struct.unpack("<II", keymap_req[0])
    assert fmt == vinput.KEYMAP_FORMAT_XKB_V1
    assert comp.keymap == KEYMAP.encode() + b"\x00" and size == len(comp.keymap)
    kb.close()
    comp.done.set()


def test_seat_keyboard_stays_plugged_across_commands(monkeypatch):
    made = []

    class FakeKeyboard:
        def __init__(self, socket_path, timeout=3.0):
            self.closed = False
            made.append(self)

        def _roundtrip(self):
            if self.closed:
                raise OSError("gone")

        def close(self):
            self.closed = True

    monkeypatch.setattr(vinput, "VirtualKeyboard", FakeKeyboard)
    seat = vinput.SeatKeyboard("/run/k/wayland-1")
    first = seat.plug()
    assert all(seat.plug() is first for _ in range(5)) and len(made) == 1
    first.closed = True
    assert seat.plug() is not first and len(made) == 2


def test_every_keyboard_panel_is_reopened_every_way():
    names = {p["name"] for p in scenarios.KEYBOARD_PANELS}
    assert {"launcher", "settings", "theme", "clipboard"} <= names
    launcher = next(p for p in scenarios.KEYBOARD_PANELS if p["name"] == "launcher")
    assert set(launcher["closes"]) == {"toggle", "esc", "click"} and launcher["fresh"]
    assert scenarios.SCENARIOS["keyboard-panels"] is scenarios.scenario_keyboard_panels


def test_agent_tap_releases_the_key_before_roundtrip(tmp_path):
    path = str(tmp_path / "wl")
    comp = FakeCompositor(path)
    comp.start()
    codes, keymap = vinput.text_keymap('A";\n猫A')
    assert keymap.count("repeat=no") == len(codes) == 5
    assert all(symbol in keymap for symbol in ("U0041", "U0022", "U003B", "Return", "U732B"))
    with vinput.VirtualKeyboard(path, keymap=keymap) as kb:
        kb.tap(codes["猫"])
        events = [struct.unpack("<III", data) for oid, op, data in comp.requests if oid == kb.vp_id and op == 1]
        assert [(key, state) for _, key, state in events] == [(codes["猫"], 1), (codes["猫"], 0)]
        assert events[0][0] == events[1][0]
    comp.done.set()


def test_agent_cancels_between_complete_taps_and_rotates_maps(monkeypatch):
    monkeypatch.setenv("KUWAI_SANDBOX_SESSION", "k1")
    monkeypatch.setenv("XDG_RUNTIME_DIR", "/run/k")
    pressed = []
    maps = []

    class Keyboard:
        def __init__(self, path, keymap):
            maps.append(keymap)
        def __enter__(self):
            return self
        def __exit__(self, *args):
            pass
        def tap(self, code):
            pressed.append(code)

    monkeypatch.setattr(vinput, "VirtualKeyboard", Keyboard)
    monkeypatch.setattr(vinput.time, "sleep", lambda _: None)
    value = "".join(chr(0x400 + i) for i in range(205))
    assert not vinput.type_in_jail("/run/k/wayland-1", value, lambda: len(pressed) == 202, 1)
    assert len(pressed) == 202 and len(maps) == 2
    assert pressed[200:] == pressed[:2]
    assert not vinput.type_in_jail("/run/k/wayland-1", "more", lambda: True, 1)
    assert len(maps) == 2
    with pytest.raises(vinput.VirtualPointerError):
        vinput.type_in_jail("/run/user/0/wayland-1", "x", lambda: False, 1)
