"""bin/kuwai-inhibit: apps can hold the screen on through org.freedesktop.ScreenSaver."""
import json
import os
import shutil
import struct
import subprocess
import sys
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader
from pathlib import Path

import pytest

BIN = Path(__file__).resolve().parents[1] / "bin" / "kuwai-inhibit"

def has_gi():
    return subprocess.run([sys.executable, "-c", "from gi.repository import Gio"], capture_output=True).returncode == 0


on_a_bus = pytest.mark.skipif(not shutil.which("dbus-run-session") or not has_gi(), reason="needs dbus-run-session and PyGObject")


def test_it_answers_without_pygobject_and_an_absent_bus_is_no_other_owner(tmp_path):
    fake = tmp_path / "gi"
    fake.mkdir()
    (fake / "__init__.py").write_text("raise ImportError('no gi')\n")
    env = {**os.environ, "PYTHONPATH": str(tmp_path), "DBUS_SESSION_BUS_ADDRESS": f"unix:path={tmp_path}/none"}
    r = subprocess.run([sys.executable, str(BIN)], env=env, capture_output=True, timeout=10)
    assert r.returncode == 1


def load():
    loader = SourceFileLoader("kuwai_inhibit", str(BIN))
    module = module_from_spec(spec_from_loader("kuwai_inhibit", loader))
    loader.exec_module(module)
    return module


def test_messages_read_back_in_either_byte_order(monkeypatch):
    monkeypatch.syspath_prepend(str(BIN.parents[1] / "lib"))
    import kuwai_dbus as m
    body = m.Out()
    body.s("Zen")
    body.s("Playing a película")
    data = m.pack(m.CALL, 7, [(1, "o", "/ScreenSaver"), (3, "s", "Inhibit"), (7, "s", ":1.9"), (8, "g", "ss")], bytes(body.data))
    assert m.size_of(data[:15]) == 0
    assert m.size_of(data) == len(data)
    got = m.unpack(data)
    assert (got["path"], got["member"], got["sender"], got["serial"]) == ("/ScreenSaver", "Inhibit", ":1.9", 7)
    assert got["body"].values("ss") == ["Zen", "Playing a película"]
    big = struct.pack(">cBBBIII", b"B", 1, 0, 1, 4, 9, 15) + b"\x03\x01s\0" + struct.pack(">I", 6) + b"GetFoo\0" + b"\0" + struct.pack(">I", 77)
    assert m.size_of(big) == len(big)
    got = m.unpack(big)
    assert (got["member"], got["serial"], got["body"].values("u")) == ("GetFoo", 9, [77])
    assert m.plain("/tmp/a%20b%2c") == b"/tmp/a b,"
    assert load().clean("  call\n\tin\x7fprogress ") == "call in progress"


DRIVER = r'''
import json, subprocess, sys, time
from gi.repository import Gio, GLib
bridge = subprocess.Popen([sys.argv[1]], stdout=subprocess.PIPE, text=True)
lines = []
def read():
    lines.append(json.loads(bridge.stdout.readline()))
read()
def client():
    return Gio.DBusConnection.new_for_address_sync(Gio.dbus_address_get_for_bus_sync(Gio.BusType.SESSION, None),
        Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
def call(c, path, method, args, sig):
    return c.call_sync("org.freedesktop.ScreenSaver", path, "org.freedesktop.ScreenSaver", method,
                       GLib.Variant(sig, args) if sig else None, None, Gio.DBusCallFlags.NONE, 2000, None).unpack()
one, two = client(), client()
(a,) = call(one, "/org/freedesktop/ScreenSaver", "Inhibit", ("Zen", "Playing video"), "(ss)"); read()
call(two, "/ScreenSaver", "Inhibit", ("Discord", "call\nin progress"), "(ss)"); read()
call(two, "/ScreenSaver", "UnInhibit", (a,), "(u)")
call(one, "/ScreenSaver", "UnInhibit", (a,), "(u)"); read()
active = call(one, "/ScreenSaver", "GetActive", None, None)
def refused(*a):
    try: call(*a)
    except GLib.Error as e: return Gio.dbus_error_get_remote_error(e)
bad = [refused(one, "/ScreenSaver", "Inhibit", ("x",), "(s)"), refused(one, "/ScreenSaver", "Nope", None, None), refused(one, "/", "GetActive", None, None)]
seen = one.call_sync("org.freedesktop.ScreenSaver", "/ScreenSaver", "org.freedesktop.DBus.Introspectable", "Introspect", None, None, 0, 2000, None).unpack()[0]
one.call_sync("org.freedesktop.ScreenSaver", "/ScreenSaver", "org.freedesktop.DBus.Peer", "Ping", None, None, 0, 2000, None)
two.close_sync(None); read()
many = client()
for i in range(32): call(many, "/ScreenSaver", "Inhibit", ("App", str(i)), "(ss)"); read()
bad.append(refused(many, "/ScreenSaver", "Inhibit", ("App", "one more"), "(ss)"))
many.close_sync(None); read()
last = lines.pop(); del lines[5:]
second = subprocess.run([sys.argv[1]], timeout=10).returncode
bridge.kill()
print(json.dumps({"lines": lines, "active": active, "second": second, "bad": bad, "seen": "UnInhibit" in seen, "last": last}))
'''


@on_a_bus
def test_holds_come_and_go_with_their_app_and_a_second_owner_steps_aside():
    env = {k: v for k, v in os.environ.items() if k != "DBUS_SESSION_BUS_ADDRESS"}
    r = subprocess.run(["dbus-run-session", "--", sys.executable, "-c", DRIVER, str(BIN)], env=env, capture_output=True, text=True, timeout=60)
    assert r.returncode == 0, r.stderr
    got = json.loads(r.stdout.strip().splitlines()[-1])
    assert got["lines"] == [
        [],
        [{"app": "Zen", "reason": "Playing video"}],
        [{"app": "Discord", "reason": "call in progress"}, {"app": "Zen", "reason": "Playing video"}],
        [{"app": "Discord", "reason": "call in progress"}],
        [],
    ]
    assert got["active"] == [False]
    assert got["second"] == 3
    error = "org.freedesktop.DBus.Error."
    assert got["bad"] == [error + "InvalidArgs", error + "UnknownMethod", error + "UnknownMethod", error + "LimitsExceeded"]
    assert got["seen"] is True
    assert got["last"] == []
