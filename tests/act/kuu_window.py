"""A synthetic GTK application and command driver for kuwai-sandbox-session only."""
import json
import os
from pathlib import Path
import subprocess
import sys

if (os.environ.get("XDG_RUNTIME_DIR") != "/run/k" or not os.environ.get("KUWAI_SANDBOX_SESSION")
        or os.environ.get("HOME") != "/home/sbx"):
    sys.exit("This fixture runs only in a Kuwai sandbox.")

import gi
gi.require_version("Gtk", "3.0")
from gi.repository import GLib, Gtk

rt = Path("/run/k")
log = (rt / "sight.log").open("w", buffering=1)
app = Gtk.Window(title="Build logs")
app.set_default_size(820, 470)
app.set_decorated(False)
style = Gtk.CssProvider()
style.load_from_data(b"""
window { background: #191c22; color: #f9fafc; }
label { font: 18px sans-serif; }
#title { font: bold 32px sans-serif; }
#muted { color: #a2aaba; font: 16px sans-serif; }
#error { color: #ffafa1; font: bold 21px monospace; }
button { background: #363e4d; color: white; font: bold 16px sans-serif; border-radius: 10px; padding: 12px 24px; border: none; }
""")
Gtk.StyleContext.add_provider_for_screen(app.get_screen(), style, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
column = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=20)
column.set_border_width(56)
app.add(column)


def label(text, name):
    widget = Gtk.Label(label=text, xalign=0)
    widget.set_name(name)
    widget.set_halign(Gtk.Align.START)
    column.pack_start(widget, False, False, 0)
    return widget


label("Kuwai    /    Desktop checks", "muted")
heading = label("Build failed", "title")
stats = label("Tests    ·    Python 3.14    ·    1 failure", "muted")
problem = label("ModuleNotFoundError: No module named 'yaml'", "error")
canvas = Gtk.DrawingArea()
canvas.set_size_request(380, 60)


def draw(_, ctx):
    ctx.select_font_face("sans-serif")
    ctx.set_font_size(23)
    ctx.set_source_rgb(0.85, 0.9, 1)
    ctx.move_to(4, 36)
    ctx.show_text("Artifact validation pending")


canvas.connect("draw", draw)
column.pack_start(canvas, False, False, 0)
row = Gtk.Box(spacing=24)
column.pack_start(row, False, False, 0)
retry = Gtk.Button(label="Retry build")
row.pack_start(retry, False, False, 0)
row.pack_start(Gtk.Button(label="View report"), False, False, 0)


def finish_retry():
    if not (rt / "finish-retry").exists():
        return True
    heading.set_text("Build passed")
    stats.set_text("Tests    ·    Python 3.14    ·    0 failures")
    problem.set_text("Tests passed")
    return False


def retry_build(_):
    with (rt / "retry-clicks").open("a") as clicks:
        print("clicked", file=clicks)
    heading.set_text("Build running")
    stats.set_text("Tests    ·    Python 3.14")
    problem.set_text("Retrying tests")
    GLib.timeout_add(1500, finish_retry)


def save_button(_, size):
    (rt / "retry-bounds.json").write_text(json.dumps([size.x, size.y, size.width, size.height]))


retry.connect("size-allocate", save_button)
retry.connect("clicked", retry_build)
app.connect("destroy", Gtk.main_quit)
app.show_all()
retry.grab_focus()
proc = None


def launch():
    global proc
    args = [sys.executable, "-I", "bin/kuwai-kuu", "--events", "--controls", "--screen",
            "--ocr", "--overlay", "--retry-pid", str(os.getpid())]
    build_log = rt / "minitest.log"
    if build_log.is_file():
        args.extend(["--build-log", str(build_log)])
    proc = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=log, stderr=log, text=True)
    return False


def commands():
    path = rt / "sight-command"
    if proc and path.exists():
        events = json.loads(path.read_text())
        path.unlink()
        for event in events:
            print(json.dumps(event), file=proc.stdin, flush=True)
    return True


GLib.timeout_add(800, launch)
GLib.timeout_add(100, commands)
Gtk.main()
if proc:
    proc.stdin.close()
    proc.wait(timeout=5)
