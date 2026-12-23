"""Native GTK4 + libadwaita desktop application for Kuwai Recorder."""
import os
import subprocess
import sys
import threading
from pathlib import Path

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gdk, Gio, GLib, Gtk

from .engine import (
    AUDIO_MODES,
    FPS_CHOICES,
    PRESETS,
    REPLAY_CLIP_CHOICES,
    REPLAY_WINDOW_CHOICES,
    SOURCES,
    build_replay_argv,
    build_start_argv,
    capability_badges,
    format_elapsed,
    list_recordings,
    parse_capabilities,
    parse_status,
    recordings_dir,
)

APP_CSS = """
.rec-hero {
    background: alpha(@accent_bg_color, 0.08);
    border: 1px solid alpha(@window_fg_color, 0.08);
    border-radius: 16px;
    padding: 18px;
}
.rec-hero-live {
    background: alpha(@error_bg_color, 0.14);
    border: 1px solid alpha(@error_bg_color, 0.40);
}
.rec-hero-replay {
    background: alpha(@success_bg_color, 0.12);
    border: 1px solid alpha(@success_bg_color, 0.35);
}
.rec-badge {
    background: alpha(@window_fg_color, 0.10);
    border-radius: 999px;
    padding: 3px 10px;
    font-size: 11px;
    font-weight: 600;
}
.rec-timer {
    font-size: 30px;
    font-weight: 700;
    font-variant-numeric: tabular-nums;
}
.rec-pill-active {
    background: @accent_bg_color;
    color: @accent_fg_color;
}
"""


def default_rec_bin():
    env_bin = os.environ.get("KUWAI_REC_BIN")
    if env_bin:
        return env_bin
    cand = Path(__file__).resolve().parents[2] / "bin" / "kuwai-rec"
    return str(cand) if cand.is_file() else "kuwai-rec"


class RecorderWindow(Adw.ApplicationWindow):
    """Main window with Record, Instant Replay, and Library tabs."""

    def __init__(self, app, rec_bin):
        super().__init__(application=app, title="Kuwai Recorder", default_width=640, default_height=740)
        self.rec_bin = rec_bin
        self.status = parse_status("{}")
        self.caps = parse_capabilities("{}")
        self.opts = {
            "source": "monitor",
            "fps": 60,
            "audio": "system",
            "preset": "sharp",
            "fps_mode": "vfr",
            "container": "mp4",
            "cursor": True,
            "display": "",
            "replay_seconds": 60,
        }
        self._busy = False
        self._build_ui()
        self._refresh_caps_async()
        self._poll_status_async()
        self._refresh_library()
        GLib.timeout_add_seconds(1, self._on_tick)

    def _build_ui(self):
        self.toast_overlay = Adw.ToastOverlay()
        toolbar = Adw.ToolbarView()

        header = Adw.HeaderBar()
        self.view_stack = Adw.ViewStack()
        switcher = Adw.ViewSwitcher(stack=self.view_stack, policy=Adw.ViewSwitcherPolicy.WIDE)
        header.set_title_widget(switcher)

        self.live_pill = Gtk.Label(label="Ready")
        self.live_pill.add_css_class("rec-badge")
        header.pack_end(self.live_pill)
        toolbar.add_top_bar(header)

        self.view_stack.add_titled_with_icon(self._build_record_page(), "record", "Record", "media-record-symbolic")
        self.view_stack.add_titled_with_icon(self._build_replay_page(), "replay", "Instant Replay", "media-playlist-repeat-symbolic")
        self.view_stack.add_titled_with_icon(self._build_library_page(), "library", "Library", "folder-videos-symbolic")

        toolbar.set_content(self.view_stack)
        self.toast_overlay.set_child(toolbar)
        self.set_content(self.toast_overlay)

    def _build_record_page(self):
        scroll = Gtk.ScrolledWindow(vexpand=True)
        clamp = Adw.Clamp(maximum_size=580, margin_top=16, margin_bottom=20, margin_start=16, margin_end=16)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=16)

        self.hero_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        self.hero_box.add_css_class("rec-hero")

        top_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        title_col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4, hexpand=True)
        self.hero_state_lbl = Gtk.Label(label="Ready to capture", xalign=0)
        self.hero_state_lbl.add_css_class("dim-label")
        self.hero_timer_lbl = Gtk.Label(label="00:00", xalign=0)
        self.hero_timer_lbl.add_css_class("rec-timer")
        title_col.append(self.hero_state_lbl)
        title_col.append(self.hero_timer_lbl)
        top_row.append(title_col)

        self.caps_flow = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6, valign=Gtk.Align.START)
        top_row.append(self.caps_flow)
        self.hero_box.append(top_row)

        btn_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        self.rec_btn = Gtk.Button(label="Start Recording", hexpand=True)
        self.rec_btn.add_css_class("suggested-action")
        self.rec_btn.add_css_class("pill")
        self.rec_btn.connect("clicked", self._on_toggle_record)

        self.pause_btn = Gtk.Button(label="Pause")
        self.pause_btn.add_css_class("pill")
        self.pause_btn.set_sensitive(False)
        self.pause_btn.connect("clicked", self._on_toggle_pause)
        btn_row.append(self.rec_btn)
        btn_row.append(self.pause_btn)
        self.hero_box.append(btn_row)
        box.append(self.hero_box)

        preset_group = Adw.PreferencesGroup(title="Quality Preset", description="Hardware NVENC profiles tuned for crisp text and smooth motion")
        self.preset_checks = {}
        first_chk = None
        for p in PRESETS:
            row = Adw.ActionRow(title=p["title"], subtitle=p["subtitle"])
            chk = Gtk.CheckButton(valign=Gtk.Align.CENTER)
            if first_chk is None:
                first_chk = chk
            else:
                chk.set_group(first_chk)
            if p["id"] == self.opts["preset"]:
                chk.set_active(True)
            chk.connect("toggled", self._on_preset_toggled, p["id"])
            row.add_prefix(chk)
            row.set_activatable_widget(chk)
            preset_group.add(row)
            self.preset_checks[p["id"]] = chk
        box.append(preset_group)

        cap_group = Adw.PreferencesGroup(title="Capture Setup")
        self.source_row = Adw.ComboRow(title="Source")
        self.source_row.set_model(Gtk.StringList.new([s["label"] for s in SOURCES]))
        self.source_row.connect("notify::selected", self._on_source_changed)
        cap_group.add(self.source_row)

        self.monitor_row = Adw.ComboRow(title="Display")
        self.monitor_row.set_model(Gtk.StringList.new(["Focused Monitor"]))
        self.monitor_row.connect("notify::selected", self._on_monitor_changed)
        cap_group.add(self.monitor_row)

        self.fps_row = Adw.ComboRow(title="Frame Rate")
        self.fps_row.set_model(Gtk.StringList.new([f"{f} fps" for f in FPS_CHOICES]))
        self.fps_row.set_selected(FPS_CHOICES.index(60))
        self.fps_row.connect("notify::selected", self._on_fps_changed)
        cap_group.add(self.fps_row)

        self.audio_row = Adw.ComboRow(title="Audio")
        self.audio_row.set_model(Gtk.StringList.new([a["label"] for a in AUDIO_MODES]))
        self.audio_row.set_selected(1)
        self.audio_row.connect("notify::selected", self._on_audio_changed)
        cap_group.add(self.audio_row)

        self.pacing_row = Adw.ComboRow(title="Frame Pacing")
        self.pacing_row.set_model(Gtk.StringList.new(["Variable (VFR)", "Constant (CFR)"]))
        self.pacing_row.connect("notify::selected", self._on_pacing_changed)
        cap_group.add(self.pacing_row)

        self.container_row = Adw.ComboRow(title="Container")
        self.container_row.set_model(Gtk.StringList.new(["MP4", "MKV"]))
        self.container_row.connect("notify::selected", self._on_container_changed)
        cap_group.add(self.container_row)

        self.cursor_row = Adw.SwitchRow(title="Capture Pointer", subtitle="Include the mouse cursor in recordings")
        self.cursor_row.set_active(True)
        self.cursor_row.connect("notify::active", self._on_cursor_changed)
        cap_group.add(self.cursor_row)
        box.append(cap_group)

        clamp.set_child(box)
        scroll.set_child(clamp)
        return scroll

    def _build_replay_page(self):
        scroll = Gtk.ScrolledWindow(vexpand=True)
        clamp = Adw.Clamp(maximum_size=580, margin_top=16, margin_bottom=20, margin_start=16, margin_end=16)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=16)

        self.replay_hero = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        self.replay_hero.add_css_class("rec-hero")
        self.replay_state_lbl = Gtk.Label(label="Instant Replay is off", xalign=0)
        self.replay_state_lbl.add_css_class("title-3")
        self.replay_sub_lbl = Gtk.Label(label="Continuously buffers recent screen activity in RAM with zero disk wear.", xalign=0, wrap=True)
        self.replay_sub_lbl.add_css_class("dim-label")
        self.replay_hero.append(self.replay_state_lbl)
        self.replay_hero.append(self.replay_sub_lbl)

        self.replay_toggle_btn = Gtk.Button(label="Start Replay Buffer")
        self.replay_toggle_btn.add_css_class("suggested-action")
        self.replay_toggle_btn.add_css_class("pill")
        self.replay_toggle_btn.connect("clicked", self._on_toggle_replay)
        self.replay_hero.append(self.replay_toggle_btn)
        box.append(self.replay_hero)

        cfg_group = Adw.PreferencesGroup(title="Buffer Length", description="Uses your selected quality preset, FPS, and audio settings")
        self.replay_len_row = Adw.ComboRow(title="Ring Buffer Duration")
        self.replay_len_row.set_model(Gtk.StringList.new([f"Last {s}s" for s in REPLAY_WINDOW_CHOICES]))
        self.replay_len_row.set_selected(REPLAY_WINDOW_CHOICES.index(60))
        self.replay_len_row.connect("notify::selected", self._on_replay_len_changed)
        cfg_group.add(self.replay_len_row)
        box.append(cfg_group)

        save_group = Adw.PreferencesGroup(title="Save Clip From Buffer")
        save_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8, homogeneous=True)
        self.replay_save_btns = []
        for span in REPLAY_CLIP_CHOICES:
            lbl = "Full Buffer" if not span else f"Last {span}"
            b = Gtk.Button(label=lbl)
            b.add_css_class("pill")
            b.set_sensitive(False)
            b.connect("clicked", self._on_save_replay, span)
            save_row.append(b)
            self.replay_save_btns.append(b)
        save_group.add(save_row)
        box.append(save_group)

        clamp.set_child(box)
        scroll.set_child(clamp)
        return scroll

    def _build_library_page(self):
        scroll = Gtk.ScrolledWindow(vexpand=True)
        clamp = Adw.Clamp(maximum_size=580, margin_top=16, margin_bottom=20, margin_start=16, margin_end=16)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)

        top = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        self.lib_dir_lbl = Gtk.Label(label="Recent recordings", xalign=0, hexpand=True)
        self.lib_dir_lbl.add_css_class("title-4")
        open_dir_btn = Gtk.Button(label="Open Folder")
        open_dir_btn.connect("clicked", self._on_open_folder)
        refresh_btn = Gtk.Button(icon_name="view-refresh-symbolic", tooltip_text="Refresh library")
        refresh_btn.connect("clicked", lambda *_: self._refresh_library())
        top.append(self.lib_dir_lbl)
        top.append(open_dir_btn)
        top.append(refresh_btn)
        box.append(top)

        self.lib_list = Gtk.ListBox(selection_mode=Gtk.SelectionMode.NONE)
        self.lib_list.add_css_class("boxed-list")
        box.append(self.lib_list)

        clamp.set_child(box)
        scroll.set_child(clamp)
        return scroll

    def _toast(self, msg):
        self.toast_overlay.add_toast(Adw.Toast.new(msg))

    def _run_rec_async(self, argv, on_done=None):
        def worker():
            try:
                r = subprocess.run(argv, capture_output=True, text=True, timeout=12)
                GLib.idle_add(lambda: on_done and on_done(r.returncode, r.stdout, r.stderr))
            except (OSError, subprocess.SubprocessError) as exc:
                problem = str(exc)
                GLib.idle_add(lambda: on_done and on_done(1, "", problem))
        threading.Thread(target=worker, daemon=True).start()

    def _refresh_caps_async(self):
        def done(code, out, _err):
            if code != 0:
                return
            self.caps = parse_capabilities(out)
            child = self.caps_flow.get_first_child()
            while child is not None:
                nxt = child.get_next_sibling()
                self.caps_flow.remove(child)
                child = nxt
            for b in capability_badges(self.caps):
                lbl = Gtk.Label(label=b)
                lbl.add_css_class("rec-badge")
                self.caps_flow.append(lbl)
            mons = ["Focused Monitor"] + self.caps.get("monitors", [])
            self.monitor_row.set_model(Gtk.StringList.new(mons))
        self._run_rec_async([self.rec_bin, "capabilities"], done)

    def _poll_status_async(self):
        def worker():
            try:
                r1 = subprocess.run([self.rec_bin, "status", "--json"], capture_output=True, text=True, timeout=5)
                r2 = subprocess.run([self.rec_bin, "replay", "status", "--json"], capture_output=True, text=True, timeout=5)
                rec_out = r1.stdout if r1.returncode == 0 else "{}"
                rep_out = r2.stdout if r2.returncode == 0 else "{}"
                def apply():
                    prev_rec = self.status["recording"]
                    self.status = parse_status(rec_out, rep_out)
                    self._apply_status()
                    if prev_rec and not self.status["recording"]:
                        self._refresh_library()
                GLib.idle_add(apply)
            except (OSError, subprocess.SubprocessError):
                pass
        threading.Thread(target=worker, daemon=True).start()

    def _on_tick(self):
        self._poll_status_async()
        return True

    def _apply_status(self):
        st = self.status
        rec = st["recording"]
        paused = st["paused"]
        replay = st["replay"]

        if rec:
            self.hero_box.add_css_class("rec-hero-live")
            self.hero_state_lbl.set_label("Paused" if paused else f"Recording · {st['preset'] or self.opts['preset']} · {st['fps'] or self.opts['fps']} fps")
            self.hero_timer_lbl.set_label(format_elapsed(st["elapsed"]))
            self.rec_btn.set_label("Stop Recording")
            self.rec_btn.remove_css_class("suggested-action")
            self.rec_btn.add_css_class("destructive-action")
            self.pause_btn.set_sensitive(st["can_pause"])
            self.pause_btn.set_label("Resume" if paused else "Pause")
            self.live_pill.set_label(("PAUSED " if paused else "REC ") + format_elapsed(st["elapsed"]))
        else:
            self.hero_box.remove_css_class("rec-hero-live")
            self.hero_state_lbl.set_label("Ready to capture")
            self.hero_timer_lbl.set_label("00:00")
            self.rec_btn.set_label("Start Recording")
            self.rec_btn.remove_css_class("destructive-action")
            self.rec_btn.add_css_class("suggested-action")
            self.pause_btn.set_sensitive(False)
            self.pause_btn.set_label("Pause")
            self.live_pill.set_label(f"REPLAY {st['replay_seconds']}s" if replay else "Ready")

        if replay:
            self.replay_hero.add_css_class("rec-hero-replay")
            self.replay_state_lbl.set_label(f"Buffering last {st['replay_seconds'] or self.opts['replay_seconds']}s in RAM")
            self.replay_toggle_btn.set_label("Stop Replay Buffer")
            self.replay_toggle_btn.remove_css_class("suggested-action")
            self.replay_toggle_btn.add_css_class("destructive-action")
        else:
            self.replay_hero.remove_css_class("rec-hero-replay")
            self.replay_state_lbl.set_label("Instant Replay is off")
            self.replay_toggle_btn.set_label("Start Replay Buffer")
            self.replay_toggle_btn.remove_css_class("destructive-action")
            self.replay_toggle_btn.add_css_class("suggested-action")
        for b in self.replay_save_btns:
            b.set_sensitive(replay)

    def _on_preset_toggled(self, btn, preset_id):
        if btn.get_active():
            self.opts["preset"] = preset_id

    def _on_source_changed(self, row, _pspec):
        idx = row.get_selected()
        if 0 <= idx < len(SOURCES):
            self.opts["source"] = SOURCES[idx]["id"]
            self.monitor_row.set_visible(self.opts["source"] == "monitor")

    def _on_monitor_changed(self, row, _pspec):
        idx = row.get_selected()
        mons = self.caps.get("monitors", [])
        self.opts["display"] = mons[idx - 1] if idx > 0 and (idx - 1) < len(mons) else ""

    def _on_fps_changed(self, row, _pspec):
        idx = row.get_selected()
        if 0 <= idx < len(FPS_CHOICES):
            self.opts["fps"] = FPS_CHOICES[idx]

    def _on_audio_changed(self, row, _pspec):
        idx = row.get_selected()
        if 0 <= idx < len(AUDIO_MODES):
            self.opts["audio"] = AUDIO_MODES[idx]["id"]

    def _on_pacing_changed(self, row, _pspec):
        self.opts["fps_mode"] = "cfr" if row.get_selected() == 1 else "vfr"

    def _on_container_changed(self, row, _pspec):
        self.opts["container"] = "mkv" if row.get_selected() == 1 else "mp4"

    def _on_cursor_changed(self, row, _pspec):
        self.opts["cursor"] = bool(row.get_active())

    def _on_replay_len_changed(self, row, _pspec):
        idx = row.get_selected()
        if 0 <= idx < len(REPLAY_WINDOW_CHOICES):
            self.opts["replay_seconds"] = REPLAY_WINDOW_CHOICES[idx]

    def _on_toggle_record(self, _btn):
        if self._busy:
            return
        self._busy = True
        argv = [self.rec_bin, "stop"] if self.status["recording"] else build_start_argv(self.rec_bin, self.opts)
        def done(code, _out, err):
            self._busy = False
            if code != 0 and err.strip():
                self._toast(err.strip().splitlines()[-1])
            self._poll_status_async()
            self._refresh_library()
        self._run_rec_async(argv, done)

    def _on_toggle_pause(self, _btn):
        state = "off" if self.status["paused"] else "on"
        self._run_rec_async([self.rec_bin, "pause", state, self.status["pid"]], lambda *_: self._poll_status_async())

    def _on_toggle_replay(self, _btn):
        if self.status["replay"]:
            argv = build_replay_argv(self.rec_bin, "stop")
        else:
            argv = build_replay_argv(self.rec_bin, "start", {**self.opts, "seconds": self.opts["replay_seconds"]})
        def done(code, _out, err):
            if code != 0 and err.strip():
                self._toast(err.strip().splitlines()[-1])
            self._poll_status_async()
        self._run_rec_async(argv, done)

    def _on_save_replay(self, _btn, span):
        argv = build_replay_argv(self.rec_bin, "save", {"span": span})
        def done(code, out, err):
            if code == 0:
                self._toast("Replay clip saved")
                self._refresh_library()
            elif err.strip():
                self._toast(err.strip().splitlines()[-1])
        self._run_rec_async(argv, done)

    def _on_open_folder(self, _btn):
        d = recordings_dir()
        d.mkdir(parents=True, exist_ok=True)
        subprocess.Popen(["xdg-open", str(d)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def _refresh_library(self):
        child = self.lib_list.get_first_child()
        while child is not None:
            nxt = child.get_next_sibling()
            self.lib_list.remove(child)
            child = nxt
        items = list_recordings()
        if not items:
            empty = Adw.ActionRow(title="No recordings yet", subtitle="Captured videos and saved replays will appear here.")
            self.lib_list.append(empty)
            return
        for item in items:
            row = Adw.ActionRow(title=item["name"], subtitle=f"{item['ext']} · {item['size_text']} · {item['date_text']}")
            play_btn = Gtk.Button(icon_name="media-playback-start-symbolic", valign=Gtk.Align.CENTER, tooltip_text="Play recording")
            play_btn.add_css_class("flat")
            play_btn.connect("clicked", self._on_play_file, item["path"])
            copy_btn = Gtk.Button(icon_name="edit-copy-symbolic", valign=Gtk.Align.CENTER, tooltip_text="Copy file path")
            copy_btn.add_css_class("flat")
            copy_btn.connect("clicked", self._on_copy_path, item["path"])
            del_btn = Gtk.Button(icon_name="user-trash-symbolic", valign=Gtk.Align.CENTER, tooltip_text="Delete recording")
            del_btn.add_css_class("flat")
            del_btn.connect("clicked", self._on_delete_file, item["path"])
            row.add_suffix(play_btn)
            row.add_suffix(copy_btn)
            row.add_suffix(del_btn)
            self.lib_list.append(row)

    def _on_play_file(self, _btn, path):
        subprocess.Popen(["xdg-open", path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def _on_copy_path(self, _btn, path):
        clipboard = Gdk.Display.get_default().get_clipboard()
        if clipboard:
            clipboard.set(path)
        self._toast("Copied recording path")

    def _on_delete_file(self, _btn, path):
        try:
            Path(path).unlink()
            self._toast("Recording deleted")
            self._refresh_library()
        except OSError:
            self._toast("Could not delete recording")


class KuwaiRecorderApp(Adw.Application):
    """Adwaita application entry point."""

    def __init__(self, rec_bin=None):
        super().__init__(application_id="dev.kuwai.Recorder", flags=Gio.ApplicationFlags.DEFAULT_FLAGS)
        self.rec_bin = rec_bin or default_rec_bin()

    def do_activate(self):
        Adw.StyleManager.get_default().set_color_scheme(Adw.ColorScheme.FORCE_DARK)
        provider = Gtk.CssProvider()
        provider.load_from_string(APP_CSS)
        display = Gdk.Display.get_default()
        if display:
            Gtk.StyleContext.add_provider_for_display(display, provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        win = self.props.active_window
        if not win:
            win = RecorderWindow(self, self.rec_bin)
        win.present()


def main(argv=None):
    app = KuwaiRecorderApp()
    return app.run(argv if argv is not None else sys.argv)
