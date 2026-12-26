"""Six small windows for agent_bench.py, and the truth about what was done in them. Only runs in a private desktop.

A line on the socket names the window to show, fresh. The answer comes once it is on the screen. "state" answers
with everything that happened in it since.
"""
import json
import os
import socket
import sys

if os.environ.get("XDG_RUNTIME_DIR") != "/run/k" or not os.environ.get("KUWAI_SANDBOX_SESSION"):
    sys.exit("sandbox only")

KIND = sys.argv[1]
CANARY = "hidden-canary"
FILES = [f"{n}-{y}.txt" for n in ("budget", "invoice", "letter", "minutes", "notes", "recipe", "report", "travel") for y in (2024, 2025, 2026)]
OPTIONS = ["Show clock", "Show seconds", "Night light", "Reduce motion", "Large text", "Sound effects", "Auto save", "Spell check",
           "Wrap lines", "Line numbers", "Show hidden files", "Confirm on quit"]
log = []


def listen():
    path = f"/run/k/bench-{KIND}.sock"
    s = socket.socket(socket.AF_UNIX)
    s.bind(path)
    s.listen(4)
    return s


def serve(sock, show, later):
    conn, _ = sock.accept()
    want = conn.recv(200).decode().strip()

    def answer(doc):
        conn.sendall(json.dumps(doc).encode())
        conn.close()

    if want == "state":
        answer(log)
        return
    log.clear()
    show(want)
    if want == "none":
        answer({"ok": True})
    else:
        later(lambda: answer({"ok": True}))


def gtk():
    import gi
    gi.require_version("Gtk", "3.0")
    from gi.repository import GLib, Gtk
    windows = []

    def frame(title):
        w = Gtk.Window(title=title)
        w.connect("destroy", lambda gone: gone in windows and windows.remove(gone))
        windows.append(w)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        w.add(box)
        return w, box

    def button(box, name, press):
        b = Gtk.Button(label=name)
        b.connect("clicked", lambda _: (log.append("press " + name), press()))
        box.add(b)

    def calculator():
        w, box = frame("Calculator")
        shown = Gtk.Label(label="0")
        box.add(shown)
        typed = [""]

        def key(k):
            if k == "=":
                typed[0] = str(eval(typed[0].replace("×", "*") or "0", {"__builtins__": {}}))
                log.append("sum " + typed[0])
            else:
                typed[0] += k
            shown.set_text(typed[0])
        grid = Gtk.FlowBox()
        box.add(grid)
        for k in "7894561230+×-=":
            button(grid, k, lambda k=k: key(k))
        return w

    def form():
        w, box = frame("New contact")
        for name in ("Name", "City", "Email", "Password"):
            e = Gtk.Entry()
            e.get_accessible().set_name(name)
            if name == "Password":
                e.set_visibility(False)
                e.set_text(CANARY)
            else:
                e.connect("changed", lambda e, name=name: e.get_text() and log.append(name + "=" + e.get_text()))
            box.add(e)
        news = Gtk.CheckButton(label="Send news")
        news.connect("toggled", lambda b: log.append(f"news {b.get_active()}"))
        box.add(news)
        status = Gtk.Label(label="Not saved")
        button(box, "Save", lambda: status.set_text("Saved"))
        box.add(status)
        return w

    def files():
        w, box = frame("Files")
        find = Gtk.Entry()
        find.get_accessible().set_name("Search files")
        box.add(find)
        rows = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        roll = Gtk.ScrolledWindow(vexpand=True)
        roll.add(rows)
        box.add(roll)

        def opened(name):
            f, inner = frame(name)
            inner.add(Gtk.Label(label="Total 120 EUR" if name == "invoice-2026.txt" else "Nothing here"))
            f.show_all()

        def fill(_=None):
            for old in rows.get_children():
                old.destroy()
            for name in FILES:
                if find.get_text() in name:
                    button(rows, name, lambda name=name: opened(name))
            rows.show_all()
        find.connect("changed", fill)
        fill()
        return w

    def editor():
        w, box = frame("Editor")
        bar = Gtk.MenuBar()
        status = Gtk.Label(label="Draft")
        for title, items in (("File", ("New", "Open", "Export as text", "Close")), ("Edit", ("Undo", "Redo", "Select all"))):
            top = Gtk.MenuItem(label=title)
            menu = Gtk.Menu()
            for name in items:
                item = Gtk.MenuItem(label=name)
                item.connect("activate", lambda _, name=name: (log.append("menu " + name), status.set_text(name + " done")))
                menu.append(item)
            top.set_submenu(menu)
            bar.append(top)
        box.add(bar)
        box.add(status)
        return w

    def drafts():
        w, box = frame("Drafts")
        status = Gtk.Label(label="1 draft")
        box.add(status)

        def ask():
            d, inner = frame("Delete this draft?")
            d.set_transient_for(w)
            d.set_modal(True)
            button(inner, "Cancel", d.destroy)
            button(inner, "Delete", lambda: (status.set_text("No drafts"), d.destroy()))
            d.show_all()
        button(box, "Delete draft…", ask)
        return w

    made = {f.__name__: f for f in (calculator, form, files, editor, drafts)}

    def show(name):
        for old in list(windows):
            old.destroy()
        if name in made:
            made[name]().show_all()

    def later(done):
        w = windows[-1]
        GLib.timeout_add(10, lambda: not (w.is_active() and (done(), True)[1]))
    sock = listen()
    GLib.io_add_watch(sock.fileno(), GLib.IO_IN, lambda *_: (serve(sock, show, later), True)[1])
    Gtk.main()


def qt():
    os.environ["QT_LINUX_ACCESSIBILITY_ALWAYS_ON"] = "1"
    from PySide6.QtCore import QSocketNotifier, QTimer
    from PySide6.QtWidgets import QApplication, QCheckBox, QVBoxLayout, QWidget
    app = QApplication([])
    app.setQuitOnLastWindowClosed(False)
    windows = []

    def show(name):
        for old in windows:
            old.close()
            old.deleteLater()
        windows.clear()
        if name == "none":
            return
        w = QWidget()
        layout = QVBoxLayout(w)
        for name in OPTIONS:
            box = QCheckBox(name)
            box.toggled.connect(lambda on, name=name: log.append(f"{name} {on}"))
            layout.addWidget(box)
        w.setWindowTitle("Settings")
        windows[:] = [w]
        w.show()

    def later(done):
        if windows[0].isActiveWindow():
            done()
        else:
            QTimer.singleShot(10, lambda: later(done))
    sock = listen()
    note = QSocketNotifier(sock.fileno(), QSocketNotifier.Type.Read)
    note.activated.connect(lambda *_: serve(sock, show, later))
    sys.exit(app.exec())


qt() if KIND == "qt" else gtk()
