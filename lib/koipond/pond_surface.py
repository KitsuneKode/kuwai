#!/usr/bin/env python3
import ctypes
import os
import signal
import sys
import time
from pathlib import Path

ctypes.CDLL("libgtk4-layer-shell.so", mode=ctypes.RTLD_GLOBAL)

import gi

gi.require_version("Gdk", "4.0")
gi.require_version("Gtk", "4.0")
gi.require_version("Gtk4LayerShell", "1.0")
gi.require_version("WebKit", "6.0")

from gi.repository import Gdk, Gio, GLib, Gtk, Gtk4LayerShell, WebKit


SOFTWARE_RENDERERS = ("swiftshader", "llvmpipe", "softpipe", "software")
FRAME_RATES = (30, 60)
FADE_IN_SECONDS = 0.28
PROBE_JS = (
    "(() => {"
    "  const c = document.querySelector('canvas');"
    "  const gl = c && c.getContext('webgl2');"
    "  if (!gl) return '';"
    "  const info = gl.getExtension('WEBGL_debug_renderer_info');"
    "  const renderer = String((info && gl.getParameter(info.UNMASKED_RENDERER_WEBGL)) || gl.getParameter(gl.RENDERER) || '');"
    "  return (window.__frames || 0) >= 2 ? renderer : '';"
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
        self.renderer = ""
        self.paused = False
        self.fps = FRAME_RATES[0]
        self.exit_code = 0
        self.win = None
        self.view = None
        self.probe_id = 0
        self.timeout_id = 0
        self.fade_id = 0
        self.fade_start = 0.0
        self.stdin_watch_id = 0
        self.stdin_buf = b""

    def cleanup(self):
        for attr in ("probe_id", "timeout_id", "fade_id", "stdin_watch_id"):
            source_id = getattr(self, attr, 0)
            if source_id:
                GLib.source_remove(source_id)
                setattr(self, attr, 0)

    def fail(self, code, message=""):
        if message:
            print(message, file=sys.stderr, flush=True)
        self.cleanup()
        self.exit_code = code
        self.quit()

    def do_shutdown(self):
        self.cleanup()
        Gtk.Application.do_shutdown(self)

    def do_activate(self):
        display = Gdk.Display.get_default()
        monitor = find_monitor(display, self.output) if display else None
        if monitor is None:
            self.fail(2, f"kuwai pond: output {self.output} not found")
            return

        css = Gtk.CssProvider()
        css.load_from_data(b"window, window.background { background: transparent; }")
        Gtk.StyleContext.add_provider_for_display(display, css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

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
        self.probe_id = GLib.timeout_add(120, self.probe_renderer)
        self.timeout_id = GLib.timeout_add(10000, self.on_timeout)
        self.attach_stdin()

    def attach_stdin(self):
        try:
            fd = sys.stdin.fileno()
            if os.isatty(fd):
                return
            os.set_blocking(fd, False)
            self.stdin_watch_id = GLib.io_add_watch(
                fd,
                GLib.IOCondition.IN | GLib.IOCondition.HUP | GLib.IOCondition.ERR,
                self.on_stdin,
            )
        except (OSError, ValueError):
            pass

    def apply_pause(self):
        if not self.ready or self.view is None:
            return
        flag = "true" if self.paused else "false"
        self.view.evaluate_javascript(f"window.koi && window.koi.set({{paused:{flag}}})", -1, None, None, None, None, None)

    def apply_fps(self):
        if not self.ready or self.view is None:
            return
        self.view.evaluate_javascript(f"window.koi && window.koi.set({{fps:{self.fps}}})", -1, None, None, None, None, None)

    def on_stdin(self, fd, condition):
        if condition & GLib.IOCondition.IN:
            try:
                chunk = os.read(fd, 4096)
            except BlockingIOError:
                return True
            except OSError:
                self.stdin_watch_id = 0
                return False
            if not chunk:
                self.stdin_watch_id = 0
                return False
            self.stdin_buf += chunk
            while b"\n" in self.stdin_buf:
                line, self.stdin_buf = self.stdin_buf.split(b"\n", 1)
                cmd = line.decode("utf-8", "ignore").strip().lower()
                if cmd == "pause":
                    self.paused = True
                    self.apply_pause()
                elif cmd == "resume":
                    self.paused = False
                    self.apply_pause()
                elif cmd.startswith("fps "):
                    rate = cmd[4:].strip()
                    if rate.isdigit() and int(rate) in FRAME_RATES:
                        self.fps = int(rate)
                        self.apply_fps()
                elif cmd == "quit":
                    self.cleanup()
                    self.quit()
                    return False
        if condition & (GLib.IOCondition.HUP | GLib.IOCondition.ERR):
            self.stdin_watch_id = 0
            return False
        return True

    def on_monitors_changed(self, _model, _pos, _removed, _added, display):
        if find_monitor(display, self.output) is None:
            self.quit()

    def on_load_failed(self, _view, _event, _uri, error):
        self.fail(5, f"kuwai pond: load failed: {error}")
        return True

    def on_timeout(self):
        self.timeout_id = 0
        if not self.ready:
            self.fail(3, "kuwai pond: WebGL2 did not start in time")
        return False

    def probe_renderer(self):
        if self.ready or self.view is None:
            self.probe_id = 0
            return False
        self.view.evaluate_javascript(PROBE_JS, -1, None, None, None, self.on_probe_done, None)
        return True

    def on_fade_tick(self):
        if self.view is None:
            self.fade_id = 0
            return False
        t = min(1.0, (time.monotonic() - self.fade_start) / FADE_IN_SECONDS)
        eased = 0.01 + 0.99 * (1.0 - (1.0 - t) ** 3)
        self.view.set_opacity(eased)
        if t < 1.0:
            return True
        self.fade_id = 0
        print(f"Kuwai pond ready {self.output} {self.renderer}", flush=True)
        if self.paused:
            self.apply_pause()
        return False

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
        self.renderer = renderer
        self.apply_fps()
        if self.probe_id:
            GLib.source_remove(self.probe_id)
            self.probe_id = 0
        if self.timeout_id:
            GLib.source_remove(self.timeout_id)
            self.timeout_id = 0
        self.fade_start = time.monotonic()
        self.fade_id = GLib.timeout_add(16, self.on_fade_tick)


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
