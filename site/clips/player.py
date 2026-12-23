"""A silent pretend music player on the sandbox's own bus: `player.py TITLE ARTIST COVER SECONDS`."""
import sys
import time

from gi.repository import Gio, GLib

TITLE, ARTIST, COVER, LENGTH = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]) * 1_000_000
STARTED = time.monotonic() - 41
XML = """<node><interface name="org.mpris.MediaPlayer2">
<method name="Raise"/><method name="Quit"/>
<property name="CanQuit" type="b" access="read"/><property name="CanRaise" type="b" access="read"/>
<property name="HasTrackList" type="b" access="read"/><property name="Identity" type="s" access="read"/>
<property name="DesktopEntry" type="s" access="read"/>
<property name="SupportedUriSchemes" type="as" access="read"/><property name="SupportedMimeTypes" type="as" access="read"/>
</interface><interface name="org.mpris.MediaPlayer2.Player">
<method name="Next"/><method name="Previous"/><method name="Pause"/><method name="PlayPause"/><method name="Stop"/><method name="Play"/>
<method name="Seek"><arg type="x" direction="in"/></method>
<property name="PlaybackStatus" type="s" access="read"/><property name="Rate" type="d" access="read"/>
<property name="Metadata" type="a{sv}" access="read"/><property name="Volume" type="d" access="read"/>
<property name="Position" type="x" access="read"/><property name="MinimumRate" type="d" access="read"/>
<property name="MaximumRate" type="d" access="read"/><property name="CanGoNext" type="b" access="read"/>
<property name="CanGoPrevious" type="b" access="read"/><property name="CanPlay" type="b" access="read"/>
<property name="CanPause" type="b" access="read"/><property name="CanSeek" type="b" access="read"/>
<property name="CanControl" type="b" access="read"/></interface></node>"""
VALUES = {
    "Identity": GLib.Variant("s", "Sample player"), "DesktopEntry": GLib.Variant("s", "sample-player"),
    "HasTrackList": GLib.Variant("b", False), "SupportedUriSchemes": GLib.Variant("as", []),
    "SupportedMimeTypes": GLib.Variant("as", []), "PlaybackStatus": GLib.Variant("s", "Playing"),
    "Metadata": GLib.Variant("a{sv}", {
        "mpris:trackid": GLib.Variant("o", "/sample/1"), "mpris:length": GLib.Variant("x", LENGTH),
        "mpris:artUrl": GLib.Variant("s", f"file://{COVER}"), "xesam:title": GLib.Variant("s", TITLE),
        "xesam:artist": GLib.Variant("as", [ARTIST])}),
}


def read(_bus, _sender, _path, _iface, name):
    if name == "Position":
        return GLib.Variant("x", int((time.monotonic() - STARTED) * 1_000_000) % LENGTH)
    if name in ("Rate", "Volume", "MinimumRate", "MaximumRate"):
        return GLib.Variant("d", 1.0)
    return VALUES.get(name) or GLib.Variant("b", True)


def call(_bus, _sender, _path, _iface, _name, _args, reply):
    reply.return_value(None)


def own(bus, _name):
    for iface in Gio.DBusNodeInfo.new_for_xml(XML).interfaces:
        bus.register_object("/org/mpris/MediaPlayer2", iface, call, read, None)


Gio.bus_own_name(Gio.BusType.SESSION, "org.mpris.MediaPlayer2.sample", Gio.BusNameOwnerFlags.NONE, own, None, None)
GLib.MainLoop().run()
