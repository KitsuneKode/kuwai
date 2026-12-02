#!/usr/bin/env python3
import ctypes
import signal
import sys
from pathlib import Path

ctypes.CDLL("libgtk4-layer-shell.so", mode=ctypes.RTLD_GLOBAL)

import gi

gi.require_version("Gdk", "4.0")
gi.require_version("Gtk", "4.0")
gi.require_version("Gtk4LayerShell", "1.0")
gi.require_version("WebKit", "6.0")

from gi.repository import Gdk, Gio, GLib, Gtk, Gtk4LayerShell, WebKit


SOFTWARE_RENDERERS = ("swiftshader", "llvmpipe", "softpipe", "software")
PROBE_JS = (
    "(() => {"
    "  const c = document.querySelector('canvas');"
    "  const gl = c && c.getContext('webgl2');"
    "  if (!gl) return '';"
    "  const info = gl.getExtension('WEBGL_debug_renderer_info');"
    "  const renderer = String((info && gl.getParameter(info.UNMASKED_RENDERER_WEBGL)) || gl.getParameter(gl.RENDERER) || '');"
    "  return (window.__frames || 0) >= 1 ? renderer : '';"
    "})()"
)


def find_monitor(display, output):
    monitors = display.get_monitors()
    for index in range(monitors.get_n_items()):
        monitor = monitors.get_item(index)
        if monitor and monitor.get_connector() == output:
            return monitor
    return None


class PondApp(Gtk.Application):
    def __init__(self, output, page):
        super().__init__(flags=Gio.ApplicationFlags.NON_UNIQUE)
        self.output = output
        self.page = Path(page).resolve().as_uri()
        self.ready = False
        self.exit_code = 0
        self.win = None
        self.view = None
        self.probe_id = 0
        self.timeout_id = 0

    def fail(self, code, message=""):
        if message:
            print(message, file=sys.stderr, flush=True)
        self.exit_code = code
        self.quit()

    def do_activate(self):
        display = Gdk.Display.get_default()
        monitor = find_monitor(display, self.output) if display else None
        if monitor is None:
            self.fail(2, f"kuwai pond: output {self.output} not found")
            return

        win = Gtk.ApplicationWindow(application=self)
        win.set_decorated(False)
        Gtk4LayerShell.init_for_window(win)
        Gtk4LayerShell.set_layer(win, Gtk4LayerShell.Layer.BOTTOM)
        Gtk4LayerShell.set_namespace(win, "kuwai.pond")
        Gtk4LayerShell.set_monitor(win, monitor)
        Gtk4LayerShell.set_exclusive_zone(win, -1)
        Gtk4LayerShell.set_keyboard_mode(win, Gtk4LayerShell.KeyboardMode.NONE)
        for edge in (
            Gtk4LayerShell.Edge.TOP,
            Gtk4LayerShell.Edge.BOTTOM,
            Gtk4LayerShell.Edge.LEFT,
            Gtk4LayerShell.Edge.RIGHT,
        ):
            Gtk4LayerShell.set_anchor(win, edge, True)

        session = WebKit.NetworkSession.new_ephemeral()
        settings = WebKit.Settings()
        settings.set_enable_webgl(True)
        settings.set_hardware_acceleration_policy(WebKit.HardwareAccelerationPolicy.ALWAYS)
        settings.set_enable_developer_extras(False)
        settings.set_enable_media_stream(False)
        settings.set_enable_javascript(True)
        settings.set_javascript_can_open_windows_automatically(False)

        view = WebKit.WebView(network_session=session, settings=settings)
        view.set_is_muted(True)
        view.set_focusable(False)
        view.set_can_focus(False)
        view.set_opacity(0.01)
        bg = Gdk.RGBA()
        bg.parse("rgba(0,0,0,0)")
        view.set_background_color(bg)
        view.connect("context-menu", lambda *_args: True)
        view.connect("load-failed", self.on_load_failed)
        view.connect("web-process-terminated", lambda *_args: self.fail(6, "kuwai pond: web process terminated"))
        view.load_uri(self.page)

        monitors = display.get_monitors()
        monitors.connect("items-changed", self.on_monitors_changed, display)

        win.set_child(view)
        win.present()
        self.win = win
        self.view = view
        self.probe_id = GLib.timeout_add(250, self.probe_renderer)
        self.timeout_id = GLib.timeout_add(10000, self.on_timeout)

    def on_monitors_changed(self, _model, _pos, _removed, _added, display):
        if find_monitor(display, self.output) is None:
            self.quit()

    def on_load_failed(self, _view, _event, _uri, error):
        self.fail(5, f"kuwai pond: load failed: {error}")
        return True

    def on_timeout(self):
        if not self.ready:
            self.fail(3, "kuwai pond: WebGL2 did not start in time")
        return False

    def probe_renderer(self):
        if self.ready or self.view is None:
            return False
        self.view.evaluate_javascript(PROBE_JS, -1, None, None, None, self.on_probe_done, None)
        return True

    def on_probe_done(self, view, result, _user_data):
        if self.ready:
            return
        try:
            value = view.evaluate_javascript_finish(result)
            renderer = value.to_string() if value and value.is_string() else ""
        except GLib.Error:
            return
        if not renderer:
            return
        lower = renderer.lower()
        if any(token in lower for token in SOFTWARE_RENDERERS):
            self.fail(4, f"kuwai pond: refusing software WebGL renderer ({renderer})")
            return
        self.ready = True
        view.set_opacity(1.0)
        print(f"Kuwai pond ready {self.output} {renderer}", flush=True)


def main():
    if len(sys.argv) != 3:
        print("usage: pond_surface.py OUTPUT PAGE_HTML", file=sys.stderr)
        return 2
    app = PondApp(sys.argv[1], sys.argv[2])
    for sig in (signal.SIGINT, signal.SIGTERM):
        signal.signal(sig, lambda *_args, _app=app: GLib.idle_add(_app.quit))
    app.run([])
    return app.exit_code


if __name__ == "__main__":
    sys.exit(main())
