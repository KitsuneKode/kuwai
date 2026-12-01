"""Frame pacing on every screen, as an app sees it: kuwai perf's frame-time probe.

One 1x1, almost transparent layer surface per monitor (overlay layer, no keyboard, no input
region, namespace kuwai.frameprobe so no blur rule matches it) redraws every frame, as an
animating app does. intervals_ms are the gaps between the compositor's frame callbacks: a
compositor that stalls for 160 ms shows as a 160 ms gap. presented_ms are the gaps between
presentation times, for the frames GTK asked the compositor to time (wp_presentation; few).
The probe runs as an ordinary app, so a starved app shows here too: that is the point.

Runs for --seconds, or until SIGTERM/SIGINT, then prints one JSON object on stdout:
{"monitors": {"DP-3": {"refresh_ms": 5.0, "intervals_ms": [...], "presented_ms": [...]}}, "error": ""}.
Needs GTK 4 and gtk4-layer-shell, loaded first (LD_PRELOAD=libgtk4-layer-shell.so);
kuwai perf starts it that way."""
import argparse
import json
import signal
import sys


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--seconds", type=float, default=60.0)
    ap.add_argument("--monitor", action="append", default=[])
    args = ap.parse_args()
    result = {"monitors": {}, "error": ""}
    try:
        import gi
        gi.require_version("Gtk", "4.0")
        gi.require_version("Gtk4LayerShell", "1.0")
        import cairo
        from gi.repository import GLib, Gtk, Gtk4LayerShell as Layer
    except (ImportError, ValueError) as e:
        result["error"] = f"no GTK 4 layer shell: {e}"
        print(json.dumps(result))
        return 0
    if not Layer.is_supported():
        result["error"] = "the compositor has no layer shell, or gtk4-layer-shell wasn't loaded first"
        print(json.dumps(result))
        return 0

    app = Gtk.Application(application_id=None)
    seen = {}
    windows = []

    def tick(widget, clock, state):
        now = GLib.get_monotonic_time()
        out = state["out"]
        if state["tick"]:
            out["intervals_ms"].append(round((now - state["tick"]) / 1000.0, 3))
        state["tick"] = now
        counter = clock.get_frame_counter()
        c = max(state["last"] + 1, counter - 15)
        while c < counter:
            t = clock.get_timings(c)
            if t is not None and not t.get_complete() and counter - c < 8:
                break
            p = t.get_presentation_time() if t is not None and t.get_complete() else 0
            if p:
                if state["prev"]:
                    out["presented_ms"].append(round((p - state["prev"]) / 1000.0, 3))
                state["prev"] = p
            state["last"] = c
            c += 1
        state["flip"] = not state["flip"]
        widget.queue_draw()
        return GLib.SOURCE_CONTINUE

    def draw(area, cr, w, h, state):
        cr.set_operator(cairo.OPERATOR_SOURCE)
        cr.set_source_rgba(0, 0, 0, 0.004 if state["flip"] else 0.0)
        cr.paint()

    def unclickable(win):
        surface = win.get_surface()
        if surface is not None:
            surface.set_input_region(cairo.Region())

    def activate(_app):
        css = Gtk.CssProvider()
        css.load_from_string("window.kuwai-frameprobe { background: transparent; }")
        from gi.repository import Gdk
        display = Gdk.Display.get_default()
        Gtk.StyleContext.add_provider_for_display(display, css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        monitors = display.get_monitors()
        for i in range(monitors.get_n_items()):
            mon = monitors.get_item(i)
            name = mon.get_connector() or f"monitor-{i}"
            if args.monitor and name not in args.monitor:
                continue
            rate = mon.get_refresh_rate()
            state = {"last": -1, "prev": 0, "tick": 0, "flip": False,
                     "out": {"refresh_ms": round(1e6 / rate, 3) if rate else 0.0, "intervals_ms": [], "presented_ms": []}}
            seen[name] = state["out"]
            win = Gtk.Window(application=app)
            win.add_css_class("kuwai-frameprobe")
            Layer.init_for_window(win)
            Layer.set_namespace(win, "kuwai.frameprobe")
            Layer.set_layer(win, Layer.Layer.OVERLAY)
            Layer.set_monitor(win, mon)
            Layer.set_keyboard_mode(win, Layer.KeyboardMode.NONE)
            Layer.set_anchor(win, Layer.Edge.TOP, True)
            Layer.set_anchor(win, Layer.Edge.LEFT, True)
            Layer.set_exclusive_zone(win, 0)
            area = Gtk.DrawingArea()
            area.set_content_width(1)
            area.set_content_height(1)
            area.set_draw_func(draw, state)
            win.set_child(area)
            win.set_default_size(1, 1)
            win.connect("realize", unclickable)
            win.present()
            unclickable(win)
            area.add_tick_callback(tick, state)
            windows.append(win)
        if not windows:
            result["error"] = "no monitor matched"
            app.quit()
            return
        GLib.timeout_add(int(args.seconds * 1000), stop)

    def stop(*_):
        for win in windows:
            win.destroy()
        app.quit()
        return GLib.SOURCE_REMOVE

    try:
        gi.require_version("GLibUnix", "2.0")
        from gi.repository import GLibUnix
        add_signal = GLibUnix.signal_add
    except (ImportError, ValueError):
        add_signal = GLib.unix_signal_add
    for sig in (signal.SIGTERM, signal.SIGINT):
        add_signal(GLib.PRIORITY_DEFAULT, sig, stop)
    app.connect("activate", activate)
    app.run([])
    result["monitors"] = seen
    print(json.dumps(result))
    return 0


if __name__ == "__main__":
    sys.exit(main())
