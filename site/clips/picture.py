"""A window that holds one picture you can drag away: `picture.py FILE WIDTH [COLOUR AROUND IT]`."""
import sys
from pathlib import Path

import gi

for part in ("Gdk", "Gtk"):
    gi.require_version(part, "3.0")
from gi.repository import Gdk, GdkPixbuf, Gtk

path, wide = Path(sys.argv[1]), int(sys.argv[2])
window = Gtk.Window(title=path.stem)
window.set_decorated(False)
window.connect("destroy", Gtk.main_quit)
scale = window.get_scale_factor()
sheet = GdkPixbuf.Pixbuf.new_from_file(str(path))
tall = round(wide * sheet.get_height() / sheet.get_width())


def sized(width, height, factor):
    small = sheet.scale_simple(width * factor, height * factor, GdkPixbuf.InterpType.HYPER)
    return Gdk.cairo_surface_create_from_pixbuf(small, factor, None)


def held(_, context):
    Gtk.drag_set_icon_surface(context, sized(round(wide * 0.36), round(tall * 0.36), 3))


box = Gtk.EventBox()
box.add(Gtk.Image.new_from_surface(sized(wide, tall, 3)))
box.drag_source_set(Gdk.ModifierType.BUTTON1_MASK, [], Gdk.DragAction.COPY)
box.drag_source_add_uri_targets()
box.connect("drag-begin", held)
box.connect("drag-data-get", lambda _, context, data, info, stamp: data.set_uris([path.as_uri()]))
window.add(box)
if len(sys.argv) > 3:
    window.override_background_color(Gtk.StateFlags.NORMAL, Gdk.RGBA(*(int(sys.argv[3][n:n + 2], 16) / 255 for n in (1, 3, 5)), 1))
window.show_all()
Gtk.main()
