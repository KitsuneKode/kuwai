"""Tray icons back after a shell restart or a wake, without restarting their apps.

The shell (Quickshell) is the session's org.kde.StatusNotifierWatcher. When it
restarts, the name goes and comes back, and an app is meant to register its
item again. Qt and libappindicator apps do; many Electron, Chromium and older
GTK apps never do, so their icon is gone until the app restarts.

`recover` runs once and exits. It waits (bounded) for a watcher to own the
name, lets the apps that do re-register get there first, then looks for items
still on the bus and registers each one that is missing, in the form the app
itself would have used:

  - a well-known name `org.kde.StatusNotifierItem-<pid>-<n>` (Qt, Chromium,
    Electron) is registered by that name, its item at /StatusNotifierItem;
  - an item reached only through a connection's unique name (libappindicator
    and Ayatana apps, which register an object path) is registered as
    `<unique name><path>`, the address the watcher builds for a path.

Already-registered items are compared by (owner, path), so nothing shows
twice. Every bus call has a short timeout and the whole pass has a deadline:
a peer that never answers costs at most one timeout, and with no watcher or no
items it returns at once. Runs are debounced through a lock and a stamp in the
runtime folder, so the startup run and a wake that come together do one pass.
"""
from __future__ import annotations

import fcntl
import json
import os
import re
import sys
import time
import xml.etree.ElementTree as ET

WATCHER = "org.kde.StatusNotifierWatcher"
WATCHER_PATH = "/StatusNotifierWatcher"
WATCHER_IFACE = "org.kde.StatusNotifierWatcher"
ITEM_IFACES = ("org.kde.StatusNotifierItem", "org.freedesktop.StatusNotifierItem")
DEFAULT_PATH = "/StatusNotifierItem"
AYATANA_ROOT = "/org/ayatana/NotificationItem"
ITEM_NAME = re.compile(r"^org\.(?:kde|freedesktop)\.StatusNotifierItem-[A-Za-z0-9_.-]+$")
PATH_RE = re.compile(r"^/(?:[A-Za-z0-9_]+(?:/[A-Za-z0-9_]+)*)?$")
CHILD_RE = re.compile(r"^[A-Za-z0-9_]+$")
MAX_XML = 256 * 1024
MAX_NAMES = 400
MAX_CHILDREN = 16


def split_address(address):
    """An item address as the watcher holds it: `service` or `service/path`."""
    if not isinstance(address, str) or not address:
        return None
    if address.startswith("/"):
        return None
    i = address.find("/")
    if i < 0:
        return address, DEFAULT_PATH
    return address[:i], address[i:]


def address_for(service, path):
    return service if path == DEFAULT_PATH else service + path


def interfaces_and_children(xml_text):
    """The interfaces an introspection reply names, and its child nodes."""
    if not xml_text or len(xml_text) > MAX_XML or "<!ENTITY" in xml_text:
        return set(), []
    try:
        root = ET.fromstring(xml_text)
    except ET.ParseError:
        return set(), []
    ifaces = {i.get("name") for i in root.findall("interface") if i.get("name")}
    kids = [n.get("name") for n in root.findall("node") if n.get("name") and CHILD_RE.match(n.get("name"))]
    return ifaces, kids


def has_item(xml_text):
    ifaces, _ = interfaces_and_children(xml_text)
    return any(i in ifaces for i in ITEM_IFACES)


class Deadline:
    def __init__(self, seconds, clock=time.monotonic):
        self.clock = clock
        self.end = clock() + seconds

    def left(self):
        return self.end - self.clock()

    def over(self):
        return self.left() <= 0


def probe(bus, pairs, deadline):
    """Introspection replies for (name, path) pairs, all at once when the bus can."""
    many = getattr(bus, "introspect_many", None)
    if many is not None:
        return many(pairs, max(0.0, deadline.left()))
    out = {}
    for pair in pairs:
        if deadline.over():
            break
        out[pair] = bus.introspect(*pair)
    return out


def discover(bus, deadline, skip=()):
    """Items on the bus: [(address to register, owner, path)], deduplicated."""
    found = []
    seen = set()
    skip = {s for s in skip if s}
    names = list(bus.names() or [])[:MAX_NAMES]

    def add(service, owner, path):
        if (owner, path) in seen:
            return
        seen.add((owner, path))
        found.append((address_for(service, path), owner, path))

    wellknown = []
    for name in names:
        if deadline.over():
            return found
        if ITEM_NAME.match(name or ""):
            owner = bus.owner(name)
            if owner and owner not in skip:
                wellknown.append((name, owner))
    replies = probe(bus, [(n, DEFAULT_PATH) for n, _ in wellknown], deadline)
    for name, owner in wellknown:
        if has_item(replies.get((name, DEFAULT_PATH))):
            add(name, owner, DEFAULT_PATH)

    uniques = [n for n in names if n and n.startswith(":") and n not in skip]
    pairs = [(n, DEFAULT_PATH) for n in uniques if (n, DEFAULT_PATH) not in seen] + [(n, AYATANA_ROOT) for n in uniques]
    replies = probe(bus, pairs, deadline) if not deadline.over() else {}
    kids = []
    for name in uniques:
        if has_item(replies.get((name, DEFAULT_PATH))):
            add(name, name, DEFAULT_PATH)
        _, children = interfaces_and_children(replies.get((name, AYATANA_ROOT)))
        kids += [(name, AYATANA_ROOT + "/" + k) for k in children[:MAX_CHILDREN]]
    replies = probe(bus, kids, deadline) if kids and not deadline.over() else {}
    for name, path in kids:
        if has_item(replies.get((name, path))):
            add(name, name, path)
    return found


def registered_keys(bus, addresses):
    keys = set()
    for address in addresses or []:
        parts = split_address(address)
        if not parts:
            continue
        service, path = parts
        owner = service if service.startswith(":") else bus.owner(service)
        if owner:
            keys.add((owner, path))
    return keys


def wait_for_watcher(bus, deadline, poll=0.2, sleep=time.sleep):
    while True:
        owner = bus.owner(WATCHER)
        if owner:
            return owner
        if deadline.left() <= poll:
            return None
        sleep(poll)


def recover(bus, wait=6.0, settle=2.0, budget=4.0, sleep=time.sleep, clock=time.monotonic, dry=False):
    """One pass: register the items the watcher lost (only list them when `dry`). Returns a report."""
    watcher = wait_for_watcher(bus, Deadline(wait, clock), sleep=sleep)
    if not watcher:
        return {"ok": True, "watcher": False, "registered": [], "known": 0}
    if settle > 0:
        sleep(settle)
    known = registered_keys(bus, bus.registered())
    deadline = Deadline(budget, clock)
    added = []
    for address, owner, path in discover(bus, deadline, skip=(watcher, bus.me(), "org.freedesktop.DBus")):
        if (owner, path) in known:
            continue
        if deadline.over():
            break
        if dry or bus.register(address):
            known.add((owner, path))
            added.append(address)
    return {"ok": True, "watcher": True, "registered": added, "known": len(known)}


class GioBus:
    """The session bus through Gio, every call with a short timeout and no auto-start."""

    def __init__(self, timeout_ms=250):
        from gi.repository import Gio, GLib
        self.Gio, self.GLib = Gio, GLib
        self.timeout_ms = timeout_ms
        address = Gio.dbus_address_get_for_bus_sync(Gio.BusType.SESSION, None)
        self.conn = Gio.DBusConnection.new_for_address_sync(
            address,
            Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION,
            None, None)

    def _call(self, dest, path, iface, method, params=None, reply=None):
        try:
            v = self.conn.call_sync(dest, path, iface, method, params,
                                    self.GLib.VariantType(reply) if reply else None,
                                    self.Gio.DBusCallFlags.NO_AUTO_START, self.timeout_ms, None)
        except self.GLib.Error:
            return None
        return v.unpack() if v is not None else None

    def me(self):
        return self.conn.get_unique_name()

    def names(self):
        r = self._call("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "ListNames", None, "(as)")
        return list(r[0]) if r else []

    def owner(self, name):
        r = self._call("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "GetNameOwner",
                       self.GLib.Variant("(s)", (name,)), "(s)")
        return r[0] if r else None

    def introspect(self, name, path):
        if not PATH_RE.match(path):
            return None
        r = self._call(name, path, "org.freedesktop.DBus.Introspectable", "Introspect", None, "(s)")
        return r[0] if r else None

    def introspect_many(self, pairs, within, batch=32):
        """Every reply at once (a peer that never answers costs one timeout, not one each)."""
        ctx = self.GLib.MainContext.default()
        out = {}
        end = time.monotonic() + within
        todo = [p for p in pairs if PATH_RE.match(p[1])]
        while todo and time.monotonic() < end:
            chunk, todo = todo[:batch], todo[batch:]
            pending = set(chunk)

            def done(conn, res, key):
                try:
                    out[key] = conn.call_finish(res).unpack()[0]
                except self.GLib.Error:
                    out[key] = None
                pending.discard(key)

            for key in chunk:
                self.conn.call(key[0], key[1], "org.freedesktop.DBus.Introspectable", "Introspect", None,
                               self.GLib.VariantType("(s)"), self.Gio.DBusCallFlags.NO_AUTO_START,
                               self.timeout_ms, None, done, key)
            while pending and time.monotonic() < end:
                ctx.iteration(True)
        return out

    def registered(self):
        r = self._call(WATCHER, WATCHER_PATH, "org.freedesktop.DBus.Properties", "Get",
                       self.GLib.Variant("(ss)", (WATCHER_IFACE, "RegisteredStatusNotifierItems")), "(v)")
        return list(r[0]) if r and isinstance(r[0], (list, tuple)) else []

    def register(self, address):
        r = self._call(WATCHER, WATCHER_PATH, WATCHER_IFACE, "RegisterStatusNotifierItem",
                       self.GLib.Variant("(s)", (address,)), None)
        return r is not None


def runtime_dir():
    rt = os.environ.get("XDG_RUNTIME_DIR", "")
    if rt and os.path.isdir(rt) and os.stat(rt).st_uid == os.getuid():
        return os.path.join(rt, "kuwai")
    return os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "kuwai", "run")


def debounced(folder, quiet_s, now=time.time):
    """A lock held for the pass, or None when a pass runs or just ran."""
    os.makedirs(folder, mode=0o700, exist_ok=True)
    fd = os.open(os.path.join(folder, "tray-recover.lock"), os.O_RDWR | os.O_CREAT | os.O_CLOEXEC, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        os.close(fd)
        return None
    stamp = os.path.join(folder, "tray-recover.stamp")
    try:
        if now() - os.stat(stamp).st_mtime < quiet_s:
            os.close(fd)
            return None
    except FileNotFoundError:
        pass
    return fd


def mark(folder):
    stamp = os.path.join(folder, "tray-recover.stamp")
    with open(stamp, "w", encoding="utf-8"):
        pass


def main(argv=None, bus_factory=GioBus):
    import argparse
    ap = argparse.ArgumentParser(prog="kuwai-tray-recover", description=__doc__.split("\n\n")[0])
    ap.add_argument("--wait", type=float, default=6.0, help="seconds to wait for the watcher")
    ap.add_argument("--settle", type=float, default=2.0, help="seconds left to apps that re-register themselves")
    ap.add_argument("--budget", type=float, default=4.0, help="seconds the bus scan may take")
    ap.add_argument("--quiet", type=float, default=10.0, help="skip when a pass ran this many seconds ago")
    ap.add_argument("--dry-run", action="store_true", help="list what would be registered, register nothing")
    a = ap.parse_args(argv)
    for v in (a.wait, a.settle, a.budget, a.quiet):
        if not 0 <= v <= 60:
            ap.error("times are between 0 and 60 seconds")
    folder = runtime_dir()
    fd = debounced(folder, 0 if a.dry_run else a.quiet)
    if fd is None:
        print(json.dumps({"ok": True, "skipped": "debounced"}))
        return 0
    try:
        try:
            bus = bus_factory()
        except Exception:
            print(json.dumps({"ok": False, "error": "no session bus"}))
            return 1
        report = recover(bus, wait=a.wait, settle=a.settle, budget=a.budget, dry=a.dry_run)
        if not a.dry_run:
            mark(folder)
        print(json.dumps(report))
        return 0
    finally:
        os.close(fd)


if __name__ == "__main__":
    sys.exit(main())
