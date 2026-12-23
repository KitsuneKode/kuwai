"""kuwai-paste: Ctrl+V in the seat's own keymap, the key that makes `v` there, Ctrl+Shift+V for terminals, and a clean way down when the protocol isn't there."""
import json
import os
import socket
import struct
import subprocess
import sys
import threading
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_paste as paste  # noqa: E402

KEY_DOT = 52


def xkb_or_skip():
    try:
        return paste.Xkb()
    except paste.KeymapError:
        pytest.skip("libxkbcommon is not installed")


def compiled(layout, variant="", options=""):
    xkb = xkb_or_skip()
    try:
        return xkb.keymap(names={"layout": layout, "variant": variant, "options": options})
    except paste.KeymapError:
        pytest.skip(f"xkeyboard-config has no {layout}({variant})")


@pytest.mark.parametrize("cls", ["kitty", "com.mitchellh.ghostty", "foot", "Alacritty", "org.wezfurlong.wezterm",
                                 "org.kde.konsole", "gnome-terminal-server", "drop-term", "kuwai-edit"])
def test_terminals_paste_with_shift(cls):
    assert paste.wants_shift(cls)


@pytest.mark.parametrize("cls", ["firefox", "chromium", "code", "obsidian", "", None])
def test_everything_else_pastes_with_plain_ctrl(cls):
    assert not paste.wants_shift(cls)


def test_the_main_keyboard_is_the_one_whose_keymap_is_read():
    devices = {"keyboards": [
        {"name": "video-bus", "layout": "us", "main": False},
        {"name": "at-keyboard", "layout": "us,ru", "variant": ",", "active_layout_index": 1, "main": True},
    ]}
    names, group = paste.rule_names(paste.main_keyboard(devices))
    assert names["layout"] == "us,ru" and group == 1
    devices = {"keyboards": [{"name": "real", "layout": "de"}, {"name": "virtual-keyboard", "layout": "us"}]}
    assert paste.main_keyboard(devices)["name"] == "real", "with no main, a virtual keyboard is never the seat's"
    assert paste.rule_names({})[0]["layout"] == "us"
    assert paste.rule_names({"active_layout_index": "x"})[1] == 0


def test_kb_file_option_reads_hyprctl_json():
    assert paste.kb_file_option('{"option": "input:kb_file", "str": "[[EMPTY]]", "set": false}') == ""
    assert paste.kb_file_option('{"str": "~/.config/xkb/mine.xkb"}') == "~/.config/xkb/mine.xkb"
    assert paste.kb_file_option("not json") == ""


class TableKeymap:
    """A keymap as a table: {(keycode, layout): keysym}."""

    def __init__(self, table, layouts):
        self.table, self.n = table, layouts

    def keysym(self, name):
        return ord(name)

    def layouts(self):
        return self.n

    def keycodes(self):
        return range(8, 256)

    def syms(self, kc, layout, level=0):
        s = self.table.get((kc, layout))
        return (s,) if s else ()

    def mod_mask(self, name):
        return {"Shift": 1, "Lock": 2, "Control": 4, "Mod2": 16}[name]


def test_the_active_layout_wins_then_any_layout_then_the_us_position():
    v = ord("v")
    km = TableKeymap({(60, 0): v, (55, 1): v}, 2)
    assert paste.find_key(km, v, 0) == (52, 0)
    assert paste.find_key(km, v, 1) == (47, 1)
    km = TableKeymap({(55, 0): v}, 2)
    assert paste.find_key(km, v, 1) == (47, 0), "Russian active: the Latin layout's v, that group for the keypress"
    assert paste.find_key(TableKeymap({}, 1), v, 0) == (paste.KEY_V, 0)
    assert paste.find_key(TableKeymap({(55, 0): v}, 1), v, 7) == (47, 0), "a stale group index is clamped"


def test_the_plan_carries_the_keymaps_own_modifiers_and_locks():
    km = TableKeymap({(55, 0): ord("v")}, 1)
    assert paste.plan(km, 0, False) == {"key": 47, "group": 0, "mods": 4, "locked": 0}
    assert paste.plan(km, 0, True, caps=True, num=True) == {"key": 47, "group": 0, "mods": 5, "locked": 18}


@pytest.mark.parametrize("layout,variant,group,want", [
    ("us", "", 0, (paste.KEY_V, 0)),
    ("us", "dvorak", 0, (KEY_DOT, 0)),
    ("us", "colemak", 0, (paste.KEY_V, 0)),
    ("de", "", 0, (paste.KEY_V, 0)),
    ("fr", "", 0, (paste.KEY_V, 0)),
    ("jp", "", 0, (paste.KEY_V, 0)),
    ("us,ru", "", 1, (paste.KEY_V, 0)),
    ("ru,us", ",dvorak", 0, (KEY_DOT, 1)),
])
def test_real_layouts_find_their_own_v(layout, variant, group, want):
    with compiled(layout, variant) as km:
        assert paste.find_key(km, km.keysym("v"), group) == want
        p = paste.plan(km, group, True)
        assert p["mods"] == km.mod_mask("Control") | km.mod_mask("Shift") and p["mods"]
        text = km.text()
        assert text.startswith("xkb_keymap") and len(text) > 1000


def test_a_kb_file_is_compiled_as_written(tmp_path):
    xkb = xkb_or_skip()
    with compiled("us", "dvorak") as km:
        f = tmp_path / "mine.xkb"
        f.write_text(km.text())
    keymap, group = paste.seat_keymap(xkb, {"layout": "us", "active_layout_index": 0}, str(f))
    with keymap:
        assert paste.find_key(keymap, keymap.keysym("v"), group) == (KEY_DOT, 0)
    keymap, _ = paste.seat_keymap(xkb, {"layout": "us"}, str(tmp_path / "missing.xkb"))
    with keymap:
        assert paste.find_key(keymap, keymap.keysym("v"), 0) == (paste.KEY_V, 0), "an unreadable kb_file falls back to the rules"


def _global(name, iface, version):
    raw = iface.encode() + b"\x00"
    body = struct.pack("<I", name) + struct.pack("<I", len(raw)) + raw + b"\x00" * ((-len(raw)) & 3) + struct.pack("<I", version)
    return struct.pack("<IHH", 2, 0, 8 + len(body)) + body


class FakeCompositor(threading.Thread):
    def __init__(self, path, keyboard=True):
        super().__init__(daemon=True)
        self.srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.srv.bind(path)
        self.srv.listen(1)
        self.srv.settimeout(5)
        self.keyboard = keyboard
        self.requests = []
        self.keymap = None

    def run(self):
        try:
            conn, _ = self.srv.accept()
        except OSError:
            return
        buf = b""
        while True:
            try:
                data, fds, _f, _a = socket.recv_fds(conn, 65536, 4)
            except OSError:
                break
            for fd in fds:
                os.lseek(fd, 0, os.SEEK_SET)
                self.keymap = os.read(fd, 1 << 20)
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
                    g = _global(1, "wl_seat", 9)
                    if self.keyboard:
                        g += _global(2, "zwp_virtual_keyboard_manager_v1", 1)
                    conn.sendall(g)
                if oid == 1 and op == 0:
                    (cb,) = struct.unpack_from("<I", payload, 0)
                    conn.sendall(struct.pack("<IHHI", cb, 0, 12, 0))
        conn.close()


def fake_hyprctl(devices, calls, dispatch_ok=True):
    def run(*args, timeout=2.0):
        calls.append(args)
        if args[:1] == ("devices",):
            return json.dumps(devices)
        if args[:1] == ("activewindow",):
            return '{"address":"0xabc"}'
        if args[:1] == ("getoption",):
            return '{"str": "[[EMPTY]]"}'
        if args[:1] == ("dispatch",):
            return "ok" if dispatch_ok else None
        return None
    return run


def keyboard_events(comp):
    kb_id = next(struct.unpack("<II", p)[1] for oid, op, p in comp.requests if op == 0 and oid not in (1, 2) and len(p) == 8)
    out = []
    for oid, op, p in comp.requests:
        if oid != kb_id:
            continue
        if op == 1:
            _t, key, state = struct.unpack("<III", p)
            out.append(("key", key, state))
        elif op == 2:
            out.append(("mods",) + struct.unpack("<IIII", p))
    return out


def test_a_dvorak_seat_pastes_into_a_terminal_through_the_virtual_keyboard(tmp_path, monkeypatch):
    xkb_or_skip()
    path = str(tmp_path / "wl")
    comp = FakeCompositor(path)
    comp.start()
    calls = []
    monkeypatch.setattr(paste, "hyprctl", fake_hyprctl({"keyboards": [{"name": "kb", "layout": "us", "variant": "dvorak", "main": True, "capsLock": True}]}, calls))
    code, report = paste.paste("kitty", env={"WAYLAND_DISPLAY": path})
    comp.join(5)
    assert code == 0 and report["via"] == "virtual-keyboard"
    assert not any(c[0] == "dispatch" for c in calls)
    assert comp.keymap and comp.keymap.startswith(b"xkb_keymap") and comp.keymap.endswith(b"\x00")
    ev = keyboard_events(comp)
    ctrl_shift = report["mods"]
    assert ev[0] == ("mods", ctrl_shift, 0, report["locked"], 0) and report["locked"], "Caps Lock stays as the seat has it"
    assert ev[1] == ("key", KEY_DOT, 1) and ev[2] == ("key", KEY_DOT, 0)
    assert ev[3] == ("mods", 0, 0, report["locked"], 0)
    destroy = [r for r in comp.requests if r[1] == 3]
    assert destroy, "the device is unplugged when done"


def test_a_compositor_without_the_protocol_falls_back_to_hyprland(tmp_path, monkeypatch):
    path = str(tmp_path / "wl")
    comp = FakeCompositor(path, keyboard=False)
    comp.start()
    calls = []
    monkeypatch.setattr(paste, "hyprctl", fake_hyprctl({}, calls))
    code, report = paste.paste("foot", address="0xabc", env={"WAYLAND_DISPLAY": path})
    comp.join(5)
    assert code == 0 and report["via"] == "hyprland"
    d = [c for c in calls if c[0] == "dispatch"]
    assert d == [("dispatch", 'hl.dsp.send_shortcut({ mods = "CTRL SHIFT", key = "V", window = "address:0xabc" })')]


def test_focus_change_during_paste_does_not_send_unaddressed_keys(monkeypatch):
    def moved(*args, **kwargs):
        if args[0] == "activewindow":
            return '{"address":"0xdef"}'
        if args[0] == "dispatch":
            pytest.fail("dispatched after focus moved")
        return None

    monkeypatch.setattr(paste, "hyprctl", moved)
    monkeypatch.setattr(paste, "send_wtype", lambda *_: pytest.fail("typed into another window"))
    monkeypatch.setattr(paste, "send_virtual", lambda *_: pytest.fail("used virtual keyboard"))
    for env in ({}, {"WAYLAND_DISPLAY": "/fake"}):
        assert paste.paste("kitty", address="0xabc", env=env)[0] == paste.EXIT_NO_KEYS


def test_a_bad_address_is_never_put_in_the_dispatch(monkeypatch):
    calls = []
    monkeypatch.setattr(paste, "hyprctl", fake_hyprctl({}, calls))
    paste.paste("firefox", address='0x1" }) os.execute("x', env={})
    d = [c for c in calls if c[0] == "dispatch"]
    assert d == [("dispatch", 'hl.dsp.send_shortcut({ mods = "CTRL", key = "V" })')]


def test_with_no_way_to_send_keys_it_exits_5(monkeypatch):
    calls = []
    monkeypatch.setattr(paste, "hyprctl", fake_hyprctl({}, calls, dispatch_ok=False))
    monkeypatch.setattr("shutil.which", lambda name: None)
    code, report = paste.paste("firefox", env={})
    assert code == paste.EXIT_NO_KEYS and report["via"] is None


def test_without_a_named_socket_no_socket_is_guessed(monkeypatch):
    monkeypatch.setattr(paste, "send_virtual", lambda *a: pytest.fail("connected to a socket nobody named"))
    monkeypatch.setattr(paste, "hyprctl", fake_hyprctl({}, []))
    assert paste.wayland_socket({}) is None
    assert paste.wayland_socket({"WAYLAND_DISPLAY": "wayland-1"}) is None
    assert paste.wayland_socket({"WAYLAND_DISPLAY": "wayland-1", "XDG_RUNTIME_DIR": "/r"}) == "/r/wayland-1"
    assert paste.paste("firefox", env={})[1]["via"] == "hyprland"


def test_the_cli_dry_run_prints_a_plan(tmp_path):
    bindir = tmp_path / "bin"
    bindir.mkdir()
    (bindir / "hyprctl").write_text("#!/bin/sh\nexit 1\n")
    (bindir / "hyprctl").chmod(0o755)
    env = {"HOME": str(tmp_path), "PATH": f"{bindir}:/usr/bin:/bin"}
    r = subprocess.run([str(ROOT / "bin/kuwai-paste"), "--dry-run", "--class", "kitty"], env=env, capture_output=True, text=True, timeout=10)
    assert r.returncode == 0, r.stderr
    out = json.loads(r.stdout)
    assert out["via"] == "plan" and out["shift"] is True


def test_hyprland_is_asked_on_its_own_socket(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_RUNTIME_DIR", str(tmp_path))
    monkeypatch.setenv("HYPRLAND_INSTANCE_SIGNATURE", "s")
    (tmp_path / "hypr/s").mkdir(parents=True)
    asked = []
    with socket.socket(socket.AF_UNIX) as server:
        server.bind(str(tmp_path / "hypr/s/.socket.sock"))
        server.listen(1)

        def serve():
            link, _ = server.accept()
            with link:
                asked.append(link.recv(4096))
                link.sendall(b'{"a": ')
                link.sendall(b"1}")

        thread = threading.Thread(target=serve, daemon=True)
        thread.start()
        assert json.loads(paste.hyprctl("devices", "-j")) == {"a": 1}
        thread.join(5)
    assert asked == [b"j/devices"]


def test_without_the_socket_hyprctl_is_asked(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_RUNTIME_DIR", str(tmp_path))
    monkeypatch.setenv("HYPRLAND_INSTANCE_SIGNATURE", "s")
    fake = tmp_path / "hyprctl"
    fake.write_text('#!/bin/sh\necho "said $*"\n')
    fake.chmod(0o755)
    monkeypatch.setenv("PATH", f"{tmp_path}:/usr/bin:/bin")
    assert paste.hyprctl("devices", "-j") == "said devices -j\n"


def test_the_keys_own_arguments_are_read_without_argparse():
    assert paste.quick_args(["--unknown"]) is None
