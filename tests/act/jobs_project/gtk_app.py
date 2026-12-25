import gi

gi.require_version("Gtk", "4.0")
from gi.repository import Gtk  # noqa: E402


def open_window(app):
    window = Gtk.ApplicationWindow(application=app, title="Gtk four")
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
    title, loud, save, said = Gtk.Entry(), Gtk.Switch(), Gtk.Button(label="Save"), Gtk.Label(label="Not saved")
    title.update_property([Gtk.AccessibleProperty.LABEL], ["Title"])
    loud.update_property([Gtk.AccessibleProperty.LABEL], ["Loud"])
    save.connect("clicked", lambda _: said.set_label(f"Saved {title.get_text()} {loud.get_active()}"))
    for part in (title, loud, save, said):
        box.append(part)
    window.set_child(box)
    window.present()


app = Gtk.Application(application_id="org.example.Jobs")
app.connect("activate", open_window)
app.run([])
