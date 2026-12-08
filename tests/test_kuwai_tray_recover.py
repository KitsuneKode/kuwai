"""kuwai-tray-recover: tray items the watcher lost come back once, in the form their app uses, never twice, and the pass never hangs."""
import json
import os
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_tray as tray  # noqa: E402

ITEM_XML = '<node><interface name="org.kde.StatusNotifierItem"/><interface name="org.freedesktop.DBus.Properties"/></node>'
OTHER_XML = '<node><interface name="org.gtk.Application"/></node>'


def tree(*kids):
    return "<node>" + "".join(f'<node name="{k}"/>' for k in kids) + "</node>"


class FakeBus:
    def __init__(self, names=None, owners=None, objects=None, registered=None, watcher=":1.1", slow=None, clock=None):
        self.objects = objects or {}
        self.owners = dict(owners or {})
        if watcher:
            self.owners[tray.WATCHER] = watcher
        self._names = list(names or [])
        self._registered = list(registered or [])
        self.calls = []
        self.registered_now = []
        self.slow = slow or set()
        self.clock = clock

    def me(self):
        return ":1.99"

    def names(self):
        return list(self._names) + list(self.owners)

    def owner(self, name):
        if name.startswith(":"):
            return name
        return self.owners.get(name)

    def introspect(self, name, path):
        self.calls.append((name, path))
        if name in self.slow and self.clock is not None:
            self.clock.t += 0.25
            return None
        return self.objects.get((name, path))

    def registered(self):
        return list(self._registered)

    def register(self, address):
        self.registered_now.append(address)
        self._registered.append(address)
        return True


class Clock:
    def __init__(self):
        self.t = 0.0

    def __call__(self):
        return self.t

    def sleep(self, s):
        self.t += s


def run(bus, **kw):
    clock = bus.clock or Clock()
    return tray.recover(bus, sleep=clock.sleep, clock=clock, **kw)


def test_a_chromium_item_by_well_known_name_and_an_ayatana_item_by_path_are_registered():
    bus = FakeBus(
        names=[":1.40", ":1.50"],
        owners={"org.kde.StatusNotifierItem-4242-1": ":1.40"},
        objects={
            ("org.kde.StatusNotifierItem-4242-1", "/StatusNotifierItem"): ITEM_XML,
            (":1.40", "/StatusNotifierItem"): ITEM_XML,
            (":1.50", "/org/ayatana/NotificationItem"): tree("steam"),
            (":1.50", "/org/ayatana/NotificationItem/steam"): ITEM_XML,
        },
    )
    report = run(bus)
    assert report["watcher"] is True
    assert bus.registered_now == [
        "org.kde.StatusNotifierItem-4242-1",
        ":1.50/org/ayatana/NotificationItem/steam",
    ], "the well-known name wins over its own unique name, so the item is not registered twice"


def test_items_the_watcher_already_holds_are_left_alone_in_either_form():
    bus = FakeBus(
        names=[":1.40", ":1.50"],
        owners={"org.kde.StatusNotifierItem-4242-1": ":1.40"},
        objects={
            ("org.kde.StatusNotifierItem-4242-1", "/StatusNotifierItem"): ITEM_XML,
            (":1.40", "/StatusNotifierItem"): ITEM_XML,
            (":1.50", "/org/ayatana/NotificationItem"): tree("steam"),
            (":1.50", "/org/ayatana/NotificationItem/steam"): ITEM_XML,
        },
        registered=[":1.40/StatusNotifierItem", ":1.50/org/ayatana/NotificationItem/steam"],
    )
    report = run(bus)
    assert bus.registered_now == []
    assert report["registered"] == [] and report["known"] == 2


def test_objects_that_are_not_items_and_odd_child_names_are_ignored():
    bus = FakeBus(
        names=[":1.60", ":1.61"],
        objects={
            (":1.60", "/StatusNotifierItem"): OTHER_XML,
            (":1.61", "/org/ayatana/NotificationItem"): tree("ok_one", "../escape", "a b"),
            (":1.61", "/org/ayatana/NotificationItem/ok_one"): OTHER_XML,
        },
    )
    run(bus)
    assert bus.registered_now == []
    assert all(".." not in p and " " not in p for _, p in bus.calls)


def test_the_watcher_and_this_connection_are_never_probed():
    bus = FakeBus(names=[":1.1", ":1.99", ":1.7"], objects={(":1.7", "/StatusNotifierItem"): ITEM_XML})
    run(bus)
    probed = {n for n, _ in bus.calls}
    assert ":1.1" not in probed and ":1.99" not in probed
    assert bus.registered_now == [":1.7"]


def test_no_watcher_returns_without_touching_the_bus_after_a_bounded_wait():
    clock = Clock()
    bus = FakeBus(names=[":1.7"], objects={(":1.7", "/StatusNotifierItem"): ITEM_XML}, watcher=None, clock=clock)
    report = tray.recover(bus, wait=1.0, sleep=clock.sleep, clock=clock)
    assert report == {"ok": True, "watcher": False, "registered": [], "known": 0}
    assert bus.calls == [] and bus.registered_now == []
    assert clock.t <= 1.0


def test_no_items_is_a_quiet_pass():
    bus = FakeBus(names=[":1.7", ":1.8"])
    report = run(bus)
    assert report["registered"] == []


def test_peers_that_never_answer_cannot_hold_the_pass_past_its_deadline():
    clock = Clock()
    names = [f":1.{i}" for i in range(100, 200)]
    bus = FakeBus(names=names, slow=set(names), clock=clock)
    tray.recover(bus, settle=0, budget=2.0, sleep=clock.sleep, clock=clock)
    assert clock.t <= 2.0 + 0.25 + 1e-9
    assert len(bus.calls) <= 10


def test_addresses_split_like_the_watcher_splits_them():
    assert tray.split_address("org.kde.StatusNotifierItem-1-1") == ("org.kde.StatusNotifierItem-1-1", "/StatusNotifierItem")
    assert tray.split_address(":1.5/org/ayatana/NotificationItem/x") == (":1.5", "/org/ayatana/NotificationItem/x")
    assert tray.split_address("/StatusNotifierItem") is None
    assert tray.split_address("") is None
    assert tray.address_for(":1.5", "/StatusNotifierItem") == ":1.5"


def test_introspection_that_is_huge_or_declares_entities_is_not_parsed():
    bomb = '<!DOCTYPE n [<!ENTITY a "aaaa">]><node><interface name="org.kde.StatusNotifierItem"/></node>'
    assert tray.has_item(bomb) is False
    assert tray.has_item("<node>" + " " * (tray.MAX_XML + 1) + "</node>") is False
    assert tray.has_item("<node><broken") is False


def test_a_second_run_inside_the_quiet_window_is_skipped(tmp_path):
    fd = tray.debounced(str(tmp_path), 10)
    assert fd is not None
    assert tray.debounced(str(tmp_path), 10) is None, "a pass running holds the lock"
    tray.mark(str(tmp_path))
    os.close(fd)
    assert tray.debounced(str(tmp_path), 10) is None, "a pass that just ran is enough"
    fd = tray.debounced(str(tmp_path), 0)
    assert fd is not None
    os.close(fd)


def test_main_reports_a_missing_bus_and_exits(tmp_path, monkeypatch, capsys):
    monkeypatch.setenv("XDG_RUNTIME_DIR", str(tmp_path))

    def broken():
        raise OSError("no bus")

    assert tray.main(["--wait", "0", "--settle", "0"], bus_factory=broken) == 1
    assert json.loads(capsys.readouterr().out)["ok"] is False


def test_main_refuses_unbounded_times(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_RUNTIME_DIR", str(tmp_path))
    with pytest.raises(SystemExit):
        tray.main(["--wait", "999"])


def test_the_helper_exits_on_a_dead_bus(tmp_path):
    env = {"HOME": str(tmp_path), "PATH": "/usr/bin:/bin", "XDG_RUNTIME_DIR": str(tmp_path),
           "DBUS_SESSION_BUS_ADDRESS": f"unix:path={tmp_path}/no-bus"}
    r = subprocess.run([str(ROOT / "bin/kuwai-tray-recover"), "--wait", "0.2", "--settle", "0"],
                       env=env, capture_output=True, text=True, timeout=20)
    assert r.returncode in (0, 1)
    out = json.loads(r.stdout.strip().splitlines()[-1])
    assert out.get("registered", []) == []


def test_the_shell_starts_one_pass_and_a_wake_starts_another():
    qml = (ROOT / "shell/services/Tray.qml").read_text()
    assert '"/kuwai-tray-recover"' in qml and "execDetached" in qml
    guard = (ROOT / "bin/kuwai-sleepguard").read_text()
    assert "kuwai-tray-recover" in guard


FAKE_PEERS = r'''
import sys
from gi.repository import Gio, GLib
log = open(sys.argv[1], "a", buffering=1)
WATCHER_XML = """<node><interface name="org.kde.StatusNotifierWatcher">
<method name="RegisterStatusNotifierItem"><arg type="s" direction="in"/></method>
<property name="RegisteredStatusNotifierItems" type="as" access="read"/></interface></node>"""
ITEM_XML = """<node><interface name="org.kde.StatusNotifierItem">
<property name="Id" type="s" access="read"/></interface></node>"""
items = []
def watcher_call(conn, sender, path, iface, method, params, inv):
    items.append(params.unpack()[0])
    log.write("register " + params.unpack()[0] + "\n")
    inv.return_value(None)
def watcher_prop(conn, sender, path, iface, prop):
    return GLib.Variant("as", items)
def item_prop(conn, sender, path, iface, prop):
    return GLib.Variant("s", "fake")
w = Gio.bus_get_sync(Gio.BusType.SESSION, None)
w.register_object("/StatusNotifierWatcher", Gio.DBusNodeInfo.new_for_xml(WATCHER_XML).interfaces[0], watcher_call, watcher_prop, None)
Gio.bus_own_name_on_connection(w, "org.kde.StatusNotifierWatcher", Gio.BusNameOwnerFlags.NONE, None, None)
addr = Gio.dbus_address_get_for_bus_sync(Gio.BusType.SESSION, None)
flags = Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION
a = Gio.DBusConnection.new_for_address_sync(addr, flags, None, None)
a.register_object("/StatusNotifierItem", Gio.DBusNodeInfo.new_for_xml(ITEM_XML).interfaces[0], None, item_prop, None)
Gio.bus_own_name_on_connection(a, "org.kde.StatusNotifierItem-77-1", Gio.BusNameOwnerFlags.NONE, None, None)
b = Gio.DBusConnection.new_for_address_sync(addr, flags, None, None)
b.register_object("/org/ayatana/NotificationItem/fakeapp", Gio.DBusNodeInfo.new_for_xml(ITEM_XML).interfaces[0], None, item_prop, None)
log.write("ayatana " + b.get_unique_name() + "\n")
GLib.timeout_add(300, lambda: log.write("ready\n") and False)
GLib.MainLoop().run()
'''


def test_against_a_private_bus_both_kinds_of_item_reach_the_watcher(tmp_path):
    import shutil
    import time
    pytest.importorskip("gi")
    daemon = shutil.which("dbus-daemon")
    if not daemon:
        pytest.skip("no dbus-daemon")
    conf = tmp_path / "bus.conf"
    sock = tmp_path / "bus"
    conf.write_text(f"""<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>session</type><listen>unix:path={sock}</listen><auth>EXTERNAL</auth>
<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>""")
    bus = subprocess.Popen([daemon, f"--config-file={conf}", "--nofork", "--nopidfile"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    log = tmp_path / "log"
    peers = None
    try:
        for _ in range(100):
            if sock.exists():
                break
            time.sleep(0.02)
        env = {"HOME": str(tmp_path), "PATH": "/usr/bin:/bin", "XDG_RUNTIME_DIR": str(tmp_path),
               "DBUS_SESSION_BUS_ADDRESS": f"unix:path={sock}"}
        script = tmp_path / "peers.py"
        script.write_text(FAKE_PEERS)
        peers = subprocess.Popen([sys.executable, "-I", str(script), str(log)], env=env)
        for _ in range(200):
            if log.exists() and "ready" in log.read_text():
                break
            time.sleep(0.02)
        unique = next(l.split()[1] for l in log.read_text().splitlines() if l.startswith("ayatana "))
        r = subprocess.run([str(ROOT / "bin/kuwai-tray-recover"), "--settle", "0", "--wait", "2"],
                           env=env, capture_output=True, text=True, timeout=20)
        assert r.returncode == 0, r.stderr
        report = json.loads(r.stdout)
        assert sorted(report["registered"]) == sorted(["org.kde.StatusNotifierItem-77-1", unique + "/org/ayatana/NotificationItem/fakeapp"])
        r = subprocess.run([str(ROOT / "bin/kuwai-tray-recover"), "--settle", "0", "--wait", "2", "--quiet", "0"],
                           env=env, capture_output=True, text=True, timeout=20)
        assert json.loads(r.stdout)["registered"] == [], "a second pass finds both already registered"
        assert sum(1 for l in log.read_text().splitlines() if l.startswith("register ")) == 2
    finally:
        if peers:
            peers.kill()
            peers.wait()
        bus.kill()
        bus.wait()
