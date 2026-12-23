import os
import sys
import time
from pathlib import Path

if not os.getenv("KUWAI_SANDBOX_SESSION") or os.getenv("XDG_RUNTIME_DIR") != "/run/k":
    raise SystemExit("Only inside kuwai-sandbox-session")

if "--nearby" in sys.argv:
    display = os.environ["WAYLAND_DISPLAY"]
    if not display.startswith("/run/k/wayland-") or "/" in display[7:]:
        raise SystemExit("Expected a private sandbox socket")
    sys.path.insert(0, "/run/sbx-lib")
    from kuwai_vinput import VirtualPointer

    with VirtualPointer(display) as pointer:
        pointer.move_abs(960, 270, 1920, 1080)
        time.sleep(.3)
        pointer.button("left", True)
        try:
            x, y = 960, 270
            for x2, y2, frames, hold in [(960, 8, 50, .7), (1120, 94, 32, 1.0)]:
                for n in range(1, frames + 1):
                    f = n / frames
                    pointer.move_abs(x + (x2 - x) * f, y + (y2 - y) * f, 1920, 1080)
                    time.sleep(.02)
                x, y = x2, y2
                time.sleep(hold)
        finally:
            pointer.button("left", False)
    raise SystemExit(0)

import gi
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, Gtk

path = Path.home() / "Packing list.txt"
path.write_text("Passport\nTrain tickets\nPhone charger\n")
win = Gtk.Window(title="Packing list")
win.connect("destroy", Gtk.main_quit)
surface = Gtk.EventBox()
box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=16)
box.set_valign(Gtk.Align.CENTER)
box.set_halign(Gtk.Align.CENTER)
box.add(Gtk.Image.new_from_icon_name("text-x-generic", Gtk.IconSize.DIALOG))
box.add(Gtk.Label(label=path.name))
surface.add(box)
surface.drag_source_set(Gdk.ModifierType.BUTTON1_MASK, [], Gdk.DragAction.COPY)
surface.drag_source_add_uri_targets()
surface.connect("drag-data-get", lambda widget, context, data, info, stamp: data.set_uris([path.as_uri()]))
win.add(surface)
win.show_all()
Gtk.main()
