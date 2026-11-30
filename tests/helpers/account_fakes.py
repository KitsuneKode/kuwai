"""Stand-ins for AccountsService, fprintd and gnome-keyring on a private session bus.

Run inside dbus-run-session. Each call that would change something is appended
to the JSON-lines log named on the command line; nothing here touches a real
account. Prints "ready" once every name is owned.
"""
import json
import sys

from gi.repository import Gio, GLib

LOG = sys.argv[1]
READER = sys.argv[2] == "reader"
KEYRING_PASSWORD = sys.argv[3]
USER_PATH = "/org/freedesktop/Accounts/User1000"
DEVICE = "/net/reactivated/Fprint/Device/0"
state = {"name": "Old Name", "icon": "", "enrolled": ["right-index-finger"], "claimed": False, "keyring": KEYRING_PASSWORD}

XML = """<node>
 <interface name="org.freedesktop.Accounts">
  <method name="FindUserByName"><arg type="s" direction="in"/><arg type="o" direction="out"/></method>
 </interface>
 <interface name="org.freedesktop.Accounts.User">
  <method name="SetRealName"><arg type="s" direction="in"/></method>
  <method name="SetIconFile"><arg type="s" direction="in"/></method>
  <property name="RealName" type="s" access="read"/>
  <property name="IconFile" type="s" access="read"/>
  <property name="AccountType" type="i" access="read"/>
  <property name="AutomaticLogin" type="b" access="read"/>
 </interface>
 <interface name="net.reactivated.Fprint.Manager">
  <method name="GetDefaultDevice"><arg type="o" direction="out"/></method>
 </interface>
 <interface name="net.reactivated.Fprint.Device">
  <method name="Claim"><arg type="s" direction="in"/></method>
  <method name="Release"/>
  <method name="ListEnrolledFingers"><arg type="s" direction="in"/><arg type="as" direction="out"/></method>
  <method name="DeleteEnrolledFinger"><arg type="s" direction="in"/></method>
  <method name="EnrollStart"><arg type="s" direction="in"/></method>
  <method name="EnrollStop"/>
  <signal name="EnrollStatus"><arg type="s"/><arg type="b"/></signal>
  <property name="name" type="s" access="read"/>
  <property name="num-enroll-stages" type="i" access="read"/>
  <property name="scan-type" type="s" access="read"/>
 </interface>
 <interface name="org.freedesktop.Secret.Service">
  <method name="OpenSession"><arg type="s" direction="in"/><arg type="v" direction="in"/><arg type="v" direction="out"/><arg type="o" direction="out"/></method>
  <property name="Collections" type="ao" access="read"/>
 </interface>
 <interface name="org.freedesktop.Secret.Session">
  <method name="Close"/>
 </interface>
 <interface name="org.gnome.keyring.InternalUnsupportedGuiltRiddenInterface">
  <method name="ChangeWithMasterPassword"><arg type="o" direction="in"/><arg type="(oayays)" direction="in"/><arg type="(oayays)" direction="in"/></method>
 </interface>
</node>"""
NODE = Gio.DBusNodeInfo.new_for_xml(XML)


def log(entry):
    with open(LOG, "a") as f:
        f.write(json.dumps(entry) + "\n")


def iface(name):
    return next(i for i in NODE.interfaces if i.name == name)


def emit(conn, results):
    for result, done in results:
        conn.emit_signal(None, DEVICE, "net.reactivated.Fprint.Device", "EnrollStatus", GLib.Variant("(sb)", (result, done)))
    return False


def call(conn, sender, path, iname, method, params, inv):
    args = params.unpack()
    if method == "FindUserByName":
        return inv.return_value(GLib.Variant("(o)", (USER_PATH,)))
    if method in ("SetRealName", "SetIconFile"):
        log({"call": method, "arg": args[0], "interactive": bool(inv.get_message().get_flags() & Gio.DBusMessageFlags.ALLOW_INTERACTIVE_AUTHORIZATION)})
        state["name" if method == "SetRealName" else "icon"] = args[0]
        return inv.return_value(None)
    if method == "GetDefaultDevice":
        if not READER:
            return inv.return_dbus_error("net.reactivated.Fprint.Error.NoSuchDevice", "No devices available")
        return inv.return_value(GLib.Variant("(o)", (DEVICE,)))
    if method == "Claim":
        log({"call": "Claim", "arg": args[0]})
        state["claimed"] = True
        return inv.return_value(None)
    if method == "Release":
        log({"call": "Release"})
        state["claimed"] = False
        return inv.return_value(None)
    if method == "ListEnrolledFingers":
        if not state["enrolled"]:
            return inv.return_dbus_error("net.reactivated.Fprint.Error.NoEnrolledPrints", "none")
        return inv.return_value(GLib.Variant("(as)", (state["enrolled"],)))
    if method == "DeleteEnrolledFinger":
        log({"call": "DeleteEnrolledFinger", "arg": args[0], "claimed": state["claimed"]})
        state["enrolled"] = [f for f in state["enrolled"] if f != args[0]]
        return inv.return_value(None)
    if method == "EnrollStart":
        log({"call": "EnrollStart", "arg": args[0], "claimed": state["claimed"]})
        inv.return_value(None)
        if args[0] == "left-thumb":
            return
        state["enrolled"].append(args[0])
        GLib.timeout_add(50, emit, conn, [("enroll-stage-passed", False), ("enroll-finger-not-centered", False),
                                          ("enroll-stage-passed", False), ("enroll-completed", True)])
        return
    if method == "EnrollStop":
        log({"call": "EnrollStop"})
        return inv.return_value(None)
    if method == "OpenSession":
        return inv.return_value(GLib.Variant("(vo)", (GLib.Variant("s", ""), "/org/freedesktop/secrets/session/s1")))
    if method == "Close":
        return inv.return_value(None)
    if method == "ChangeWithMasterPassword":
        old, new = bytes(args[1][2]).decode(), bytes(args[2][2]).decode()
        log({"call": "ChangeWithMasterPassword", "collection": args[0], "matched": old == state["keyring"]})
        if old != state["keyring"]:
            return inv.return_dbus_error("org.freedesktop.DBus.Error.InvalidArgs", "The original password was invalid")
        state["keyring"] = new
        return inv.return_value(None)
    inv.return_dbus_error("org.freedesktop.DBus.Error.UnknownMethod", method)


def prop(conn, sender, path, iname, name):
    values = {
        "RealName": GLib.Variant("s", state["name"]), "IconFile": GLib.Variant("s", state["icon"]),
        "AccountType": GLib.Variant("i", 0), "AutomaticLogin": GLib.Variant("b", False),
        "name": GLib.Variant("s", "Fake Reader"), "num-enroll-stages": GLib.Variant("i", 2),
        "scan-type": GLib.Variant("s", "press"),
        "Collections": GLib.Variant("ao", ["/org/freedesktop/secrets/collection/login"]),
    }
    return values.get(name)


conn = Gio.bus_get_sync(Gio.BusType.SESSION, None)
for path, names in (("/org/freedesktop/Accounts", ["org.freedesktop.Accounts"]),
                    (USER_PATH, ["org.freedesktop.Accounts.User"]),
                    ("/net/reactivated/Fprint/Manager", ["net.reactivated.Fprint.Manager"]),
                    (DEVICE, ["net.reactivated.Fprint.Device"]),
                    ("/org/freedesktop/secrets", ["org.freedesktop.Secret.Service", "org.gnome.keyring.InternalUnsupportedGuiltRiddenInterface"]),
                    ("/org/freedesktop/secrets/session/s1", ["org.freedesktop.Secret.Session"])):
    for n in names:
        conn.register_object(path, iface(n), call, prop, None)
pending = {"n": 3}


def owned(*_):
    pending["n"] -= 1
    if pending["n"] == 0:
        print("ready", flush=True)


for name in ("org.freedesktop.Accounts", "net.reactivated.Fprint", "org.freedesktop.secrets"):
    Gio.bus_own_name_on_connection(conn, name, Gio.BusNameOwnerFlags.NONE, owned, None)
GLib.MainLoop().run()
