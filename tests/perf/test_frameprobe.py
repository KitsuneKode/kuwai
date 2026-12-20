"""Unit and fake-Wayland-compositor tests for the native wp_presentation frame probe."""
import array
import importlib.util
import json
import os
import select
import signal
import socket
import struct
import subprocess
import sys
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_frameprobe_wl as wl

spec = importlib.util.spec_from_file_location("kuwai_frameprobe", ROOT / "lib/kuwai_frameprobe.py")
probe = importlib.util.module_from_spec(spec)
spec.loader.exec_module(probe)


class FakeWaylandCompositor:
    """In-process AF_UNIX fake Wayland compositor implementing core + layer-shell + wp_presentation."""

    def __init__(self, sock_path, outputs, advertise_presentation=True, advertise_layer_shell=True,
                 output_version=4, presentation_flags=wl.WP_PRESENTATION_FLAG_VSYNC | wl.WP_PRESENTATION_FLAG_HW_CLOCK,
                 discard_every=0, sync_output_override=0, real_interval_scale=0.15):
        self.sock_path = Path(sock_path)
        self.outputs = outputs
        self.advertise_presentation = advertise_presentation
        self.advertise_layer_shell = advertise_layer_shell
        self.output_version = output_version
        self.presentation_flags = presentation_flags
        self.discard_every = discard_every
        self.sync_output_override = sync_output_override
        self.real_interval_scale = real_interval_scale
        self.stop_event = threading.Event()
        self.thread = None
        self.srv = None
        self.shm_pixels = []
        self.shm_pool_sizes = []
        self.layer_surfaces = {}
        self.surface_input_regions = {}
        self.surface_opaque_regions = {}
        self.destroyed_layer_surfaces = []
        self.destroyed_surfaces = []
        self.destroyed_buffers = []
        self.commits_per_output = {}
        self.client_disconnected = threading.Event()

    def start(self):
        self.srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.srv.bind(str(self.sock_path))
        self.srv.listen(4)
        self.srv.setblocking(False)
        self.thread = threading.Thread(target=self._serve, daemon=True)
        self.thread.start()

    def stop(self):
        self.stop_event.set()
        if self.thread is not None:
            self.thread.join(timeout=3.0)
        if self.srv is not None:
            try:
                self.srv.close()
            except OSError:
                pass

    def _send(self, conn, obj_id, opcode, payload=b""):
        try:
            conn.sendall(wl.pack_msg(obj_id, opcode, payload))
        except (BrokenPipeError, ConnectionResetError, OSError):
            pass

    def _serve(self):
        while not self.stop_event.is_set():
            r, _, _ = select.select([self.srv], [], [], 0.05)
            if not r:
                continue
            try:
                conn, _ = self.srv.accept()
            except OSError:
                break
            try:
                self._handle_client(conn)
            except (BrokenPipeError, ConnectionResetError, OSError):
                pass
            finally:
                try:
                    conn.close()
                except OSError:
                    pass
                self.client_disconnected.set()

    def _handle_client(self, conn):
        conn.setblocking(False)
        recv_buf = bytearray()
        objects = {1: ("wl_display", None)}
        surfaces = {}
        output_by_id = {}
        pending_events = []
        sim_clock_ns = {o["name"]: 10_000_000_000 for o in self.outputs}
        next_due = {}
        seq_counter = 0

        globals_list = [
            (1, "wl_compositor", 4),
            (2, "wl_shm", 1),
        ]
        if self.advertise_layer_shell:
            globals_list.append((3, "zwlr_layer_shell_v1", 4))
        if self.advertise_presentation:
            globals_list.append((4, "wp_presentation", 1))
        if self.output_version < 4:
            globals_list.append((5, "zxdg_output_manager_v1", 3))
        for idx, out in enumerate(self.outputs):
            globals_list.append((10 + idx, "wl_output", self.output_version))

        def flush_due():
            nonlocal seq_counter
            now = time.monotonic()
            remaining = []
            for item in pending_events:
                due, out_name, cb_id, fb_id, out_obj_id, refresh_ns, commit_no = item
                if due > now:
                    remaining.append(item)
                    continue
                sim_clock_ns[out_name] += refresh_ns
                ts_ns = sim_clock_ns[out_name]
                if cb_id:
                    self._send(conn, cb_id, wl.WL_CALLBACK_EVT_DONE, struct.pack("<I", int(ts_ns // 1_000_000) & 0xFFFFFFFF))
                    self._send(conn, 1, wl.WL_DISPLAY_EVT_DELETE_ID, struct.pack("<I", cb_id))
                    objects.pop(cb_id, None)
                if fb_id:
                    if self.discard_every and (commit_no % self.discard_every == 0):
                        self._send(conn, fb_id, wl.WP_PRESENTATION_FEEDBACK_EVT_DISCARDED)
                    else:
                        sync_id = self.sync_output_override or out_obj_id
                        self._send(conn, fb_id, wl.WP_PRESENTATION_FEEDBACK_EVT_SYNC_OUTPUT, struct.pack("<I", sync_id))
                        sec = ts_ns // 1_000_000_000
                        nsec = ts_ns % 1_000_000_000
                        seq_counter += 1
                        self._send(
                            conn,
                            fb_id,
                            wl.WP_PRESENTATION_FEEDBACK_EVT_PRESENTED,
                            struct.pack("<IIIIIII", sec >> 32, sec & 0xFFFFFFFF, nsec, refresh_ns,
                                        0, seq_counter, self.presentation_flags),
                        )
                    self._send(conn, 1, wl.WL_DISPLAY_EVT_DELETE_ID, struct.pack("<I", fb_id))
                    objects.pop(fb_id, None)
            pending_events[:] = remaining

        while not self.stop_event.is_set():
            flush_due()
            r, _, _ = select.select([conn], [], [], 0.001)
            if not r:
                continue
            try:
                data, ancdata, _, _ = conn.recvmsg(16384, socket.CMSG_SPACE(64))
            except BlockingIOError:
                continue
            fds = []
            for clevel, ctype, cdata in ancdata:
                if clevel == socket.SOL_SOCKET and ctype == socket.SCM_RIGHTS:
                    arr = array.array("i")
                    arr.frombytes(cdata[:len(cdata) - (len(cdata) % arr.itemsize)])
                    fds.extend(arr)
            if not data:
                for fd in fds:
                    os.close(fd)
                return
            recv_buf += data
            pos = 0
            while len(recv_buf) - pos >= 8:
                obj_id, word = struct.unpack_from("<II", recv_buf, pos)
                size = word >> 16
                opcode = word & 0xFFFF
                if len(recv_buf) - pos < size:
                    break
                payload = bytes(recv_buf[pos + 8:pos + size])
                pos += size
                iface, odata = objects.get(obj_id, ("", None))
                if obj_id == 1:
                    if opcode == wl.WL_DISPLAY_SYNC:
                        cb_id, = struct.unpack_from("<I", payload, 0)
                        self._send(conn, cb_id, wl.WL_CALLBACK_EVT_DONE, struct.pack("<I", 0))
                        self._send(conn, 1, wl.WL_DISPLAY_EVT_DELETE_ID, struct.pack("<I", cb_id))
                    elif opcode == wl.WL_DISPLAY_GET_REGISTRY:
                        reg_id, = struct.unpack_from("<I", payload, 0)
                        objects[reg_id] = ("wl_registry", None)
                        for gname, giface, gver in globals_list:
                            self._send(conn, reg_id, wl.WL_REGISTRY_EVT_GLOBAL,
                                       struct.pack("<I", gname) + wl.pack_string(giface) + struct.pack("<I", gver))
                elif iface == "wl_registry" and opcode == wl.WL_REGISTRY_BIND:
                    gname, = struct.unpack_from("<I", payload, 0)
                    giface, off = wl.unpack_string(payload, 4)
                    _, new_id = struct.unpack_from("<II", payload, off)
                    if giface == "wl_output":
                        out_cfg = self.outputs[gname - 10]
                        objects[new_id] = ("wl_output", out_cfg)
                        output_by_id[new_id] = out_cfg
                        self._send(conn, new_id, wl.WL_OUTPUT_EVT_MODE,
                                   struct.pack("<Iiii", wl.WL_OUTPUT_MODE_CURRENT, 2560, 1440, out_cfg["refresh_mhz"]))
                        self._send(conn, new_id, wl.WL_OUTPUT_EVT_SCALE, struct.pack("<i", out_cfg.get("scale", 1)))
                        if self.output_version >= 4:
                            self._send(conn, new_id, wl.WL_OUTPUT_EVT_NAME, wl.pack_string(out_cfg["name"]))
                        self._send(conn, new_id, wl.WL_OUTPUT_EVT_DONE)
                    elif giface == "wp_presentation":
                        objects[new_id] = ("wp_presentation", None)
                        self._send(conn, new_id, wl.WP_PRESENTATION_EVT_CLOCK_ID, struct.pack("<I", 1))
                    else:
                        objects[new_id] = (giface, None)
                elif iface == "zxdg_output_manager_v1" and opcode == wl.ZXDG_OUTPUT_MANAGER_GET_XDG_OUTPUT:
                    xdg_id, out_obj_id = struct.unpack_from("<II", payload, 0)
                    out_cfg = output_by_id[out_obj_id]
                    objects[xdg_id] = ("zxdg_output_v1", out_cfg)
                    self._send(conn, xdg_id, wl.ZXDG_OUTPUT_EVT_NAME, wl.pack_string(out_cfg["name"]))
                    self._send(conn, xdg_id, wl.ZXDG_OUTPUT_EVT_DONE)
                elif iface == "wl_compositor":
                    if opcode == wl.WL_COMPOSITOR_CREATE_SURFACE:
                        sid, = struct.unpack_from("<I", payload, 0)
                        objects[sid] = ("wl_surface", None)
                        surfaces[sid] = {"attached": 0, "cb": 0, "fb": 0, "layer_id": 0, "output_id": 0, "configured": False}
                    elif opcode == wl.WL_COMPOSITOR_CREATE_REGION:
                        rid, = struct.unpack_from("<I", payload, 0)
                        objects[rid] = ("wl_region", {"empty": True})
                elif iface == "wl_region" and opcode == wl.WL_REGION_DESTROY:
                    self._send(conn, 1, wl.WL_DISPLAY_EVT_DELETE_ID, struct.pack("<I", obj_id))
                    objects.pop(obj_id, None)
                elif iface == "wl_shm" and opcode == wl.WL_SHM_CREATE_POOL:
                    pool_id, pool_size = struct.unpack_from("<Ii", payload, 0)
                    objects[pool_id] = ("wl_shm_pool", pool_size)
                    self.shm_pool_sizes.append(pool_size)
                    if fds:
                        fd = fds.pop(0)
                        try:
                            self.shm_pixels.append(os.pread(fd, 32, 0))
                        finally:
                            os.close(fd)
                elif iface == "wl_shm_pool":
                    if opcode == wl.WL_SHM_POOL_CREATE_BUFFER:
                        bid, off, width, height, stride, fmt = struct.unpack_from("<IiiiiI", payload, 0)
                        assert off in (0, 16) and (width, height, stride, fmt) == (2, 2, 8, wl.WL_SHM_FORMAT_ARGB8888)
                        objects[bid] = ("wl_buffer", None)
                    elif opcode == wl.WL_SHM_POOL_DESTROY:
                        self._send(conn, 1, wl.WL_DISPLAY_EVT_DELETE_ID, struct.pack("<I", obj_id))
                        objects.pop(obj_id, None)
                elif iface == "wl_buffer" and opcode == wl.WL_BUFFER_DESTROY:
                    self.destroyed_buffers.append(obj_id)
                    self._send(conn, 1, wl.WL_DISPLAY_EVT_DELETE_ID, struct.pack("<I", obj_id))
                    objects.pop(obj_id, None)
                elif iface == "zwlr_layer_shell_v1" and opcode == wl.ZWLR_LAYER_SHELL_GET_LAYER_SURFACE:
                    ls_id, sid, out_obj_id, layer = struct.unpack_from("<IIII", payload, 0)
                    ns, _ = wl.unpack_string(payload, 16)
                    objects[ls_id] = ("zwlr_layer_surface_v1", sid)
                    surfaces[sid]["layer_id"] = ls_id
                    surfaces[sid]["output_id"] = out_obj_id
                    self.layer_surfaces[ls_id] = {
                        "surface_id": sid,
                        "output_id": out_obj_id,
                        "output_name": output_by_id[out_obj_id]["name"],
                        "layer": layer,
                        "namespace": ns,
                    }
                elif iface == "zwlr_layer_surface_v1":
                    info = self.layer_surfaces.get(obj_id, {})
                    if opcode == wl.ZWLR_LAYER_SURFACE_SET_SIZE:
                        info["size"] = struct.unpack_from("<II", payload, 0)
                    elif opcode == wl.ZWLR_LAYER_SURFACE_SET_ANCHOR:
                        info["anchor"], = struct.unpack_from("<I", payload, 0)
                    elif opcode == wl.ZWLR_LAYER_SURFACE_SET_EXCLUSIVE_ZONE:
                        info["exclusive_zone"], = struct.unpack_from("<i", payload, 0)
                    elif opcode == wl.ZWLR_LAYER_SURFACE_SET_KEYBOARD_INTERACTIVITY:
                        info["keyboard_interactivity"], = struct.unpack_from("<I", payload, 0)
                    elif opcode == wl.ZWLR_LAYER_SURFACE_DESTROY:
                        self.destroyed_layer_surfaces.append(obj_id)
                        self._send(conn, 1, wl.WL_DISPLAY_EVT_DELETE_ID, struct.pack("<I", obj_id))
                        objects.pop(obj_id, None)
                elif iface == "wp_presentation" and opcode == wl.WP_PRESENTATION_FEEDBACK:
                    sid, fb_id = struct.unpack_from("<II", payload, 0)
                    objects[fb_id] = ("wp_presentation_feedback", sid)
                    surfaces[sid]["fb"] = fb_id
                elif iface == "wl_surface":
                    st = surfaces[obj_id]
                    if opcode == wl.WL_SURFACE_ATTACH:
                        st["attached"], _, _ = struct.unpack_from("<Iii", payload, 0)
                    elif opcode == wl.WL_SURFACE_SET_INPUT_REGION:
                        rid, = struct.unpack_from("<I", payload, 0)
                        self.surface_input_regions[obj_id] = objects.get(rid, ("", {}))[1]
                    elif opcode == wl.WL_SURFACE_SET_OPAQUE_REGION:
                        rid, = struct.unpack_from("<I", payload, 0)
                        self.surface_opaque_regions[obj_id] = rid
                    elif opcode == wl.WL_SURFACE_FRAME:
                        cb_id, = struct.unpack_from("<I", payload, 0)
                        objects[cb_id] = ("wl_callback", obj_id)
                        st["cb"] = cb_id
                    elif opcode == wl.WL_SURFACE_COMMIT:
                        if not st["configured"]:
                            st["configured"] = True
                            self._send(conn, st["layer_id"], wl.ZWLR_LAYER_SURFACE_EVT_CONFIGURE,
                                       struct.pack("<III", 1, 1, 1))
                        elif st["attached"]:
                            out_cfg = output_by_id[st["output_id"]]
                            name = out_cfg["name"]
                            count = self.commits_per_output.get(name, 0) + 1
                            self.commits_per_output[name] = count
                            refresh_ns = round(1e12 / out_cfg["refresh_mhz"])
                            delay_s = (refresh_ns / 1e9) * self.real_interval_scale
                            now = time.monotonic()
                            due = max(now + delay_s, next_due.get(name, 0.0) + delay_s)
                            next_due[name] = due
                            pending_events.append((due, name, st["cb"], st["fb"], st["output_id"], refresh_ns, count))
                            st["cb"] = 0
                            st["fb"] = 0
                    elif opcode == wl.WL_SURFACE_DESTROY:
                        self.destroyed_surfaces.append(obj_id)
                        self._send(conn, 1, wl.WL_DISPLAY_EVT_DELETE_ID, struct.pack("<I", obj_id))
                        objects.pop(obj_id, None)
            if pos:
                del recv_buf[:pos]
            for fd in fds:
                os.close(fd)


def test_presented_frames_give_gaps_flags_and_compositor_refresh():
    out = probe.OutputState(10, 42, 4, "DP-3")
    out.refresh_mhz = 200_000
    flags = wl.WP_PRESENTATION_FLAG_VSYNC | wl.WP_PRESENTATION_FLAG_HW_CLOCK
    for idx, ts_ms in enumerate((1000, 1005, 1010, 1015), start=1):
        fb_id = 100 + idx
        out.commit_seq = idx
        out.pending_feedbacks[fb_id] = [idx, ts_ms * 1_000_000, 42]
        sec = ts_ms // 1000
        nsec = (ts_ms % 1000) * 1_000_000
        out.on_presented(fb_id, sec >> 32, sec & 0xFFFFFFFF, nsec, 5_000_000, flags)
    res = out.finish(2_000_000_000, 1_000_000_000)
    assert res["presented_ms"] == [5.0, 5.0, 5.0]
    assert res["timings"] == {"presented": 4, "discarded": 0, "untimed": 0, "aged": 0}
    assert res["flags"] == {"vsync": 4, "hw_clock": 4, "hw_completion": 0, "zero_copy": 0}
    assert res["compositor_refresh_ms"] == 5.0
    assert res["sync_output_mismatches"] == 0


def test_untimed_and_aged_frames_break_presented_gap_chain():
    out = probe.OutputState(10, 42, 4, "DP-3", max_pending=4)
    out.refresh_mhz = 200_000
    out.commit_seq = 1
    out.pending_feedbacks[10] = [1, 1_000_000, 42]
    out.on_presented(10, 0, 1, 0, 5_000_000, wl.WP_PRESENTATION_FLAG_VSYNC)
    out.commit_seq = 2
    out.pending_feedbacks[11] = [2, 6_000_000, 42]
    out.on_presented(11, 0, 0, 0, 5_000_000, 0)
    out.commit_seq = 3
    out.pending_feedbacks[12] = [3, 11_000_000, 42]
    out.on_presented(12, 0, 1, 10_000_000, 5_000_000, wl.WP_PRESENTATION_FLAG_VSYNC)
    out.commit_seq = 4
    out.pending_feedbacks[13] = [4, 16_000_000, 42]
    out.commit_seq = 8
    out.expire_stale_feedbacks(20_000_000)
    out.pending_feedbacks[14] = [8, 20_000_000, 42]
    out.on_presented(14, 0, 1, 20_000_000, 5_000_000, wl.WP_PRESENTATION_FLAG_VSYNC)
    out.pending_feedbacks[15] = [9, 25_000_000, 42]
    out.on_presented(15, 0, 1, 25_000_000, 5_000_000, wl.WP_PRESENTATION_FLAG_VSYNC)
    assert out.timings == {"presented": 4, "discarded": 0, "untimed": 1, "aged": 1}
    assert out.presented.to_ms_list() == [5.0], "neither the untimed nor the aged frame may be bridged by a gap"


def test_discarded_frame_preserves_display_gap_and_is_counted():
    out = probe.OutputState(10, 42, 4, "DP-3")
    out.refresh_mhz = 200_000
    out.pending_feedbacks[10] = [1, 1_000_000, 42]
    out.on_presented(10, 0, 1, 0, 5_000_000, wl.WP_PRESENTATION_FLAG_VSYNC)
    out.pending_feedbacks[11] = [2, 6_000_000, 42]
    out.on_discarded(11)
    out.pending_feedbacks[12] = [3, 11_000_000, 42]
    out.on_presented(12, 0, 1, 10_000_000, 5_000_000, wl.WP_PRESENTATION_FLAG_VSYNC)
    assert out.timings == {"presented": 2, "discarded": 1, "untimed": 0, "aged": 0}
    assert out.presented.to_ms_list() == [10.0], "the real 10 ms display gap across the discarded commit is preserved"


def test_sync_output_mismatch_and_bounded_interval_stream():
    out = probe.OutputState(10, 42, 4, "eDP-1", max_samples=10)
    out.refresh_mhz = 165_000
    t_ns = 1_000_000_000
    for idx in range(1, 32):
        fb_id = 100 + idx
        out.pending_feedbacks[fb_id] = [idx, t_ns, 0]
        out.on_sync_output(fb_id, 99 if idx == 5 else 42)
        sec = t_ns // 1_000_000_000
        nsec = t_ns % 1_000_000_000
        out.on_presented(fb_id, sec >> 32, sec & 0xFFFFFFFF, nsec, 6_061_000, wl.WP_PRESENTATION_FLAG_VSYNC)
        t_ns += 12_122_000 if idx == 15 else 6_061_000
    res = out.finish(2_000_000_000, 1_000_000_000)
    assert res["sync_output_mismatches"] == 1
    assert res["truncated"] is True
    assert len(res["presented_ms"]) == 10
    assert res["stream"]["presented"]["count"] == 30
    assert res["stream"]["presented"]["dropped"] == 20
    assert res["stream"]["presented"]["missed"] == 1
    assert res["stream"]["presented"]["longest_ms"] == 12.122


def test_native_probe_mixed_refresh_two_outputs_with_presentation_feedback(tmp_path):
    sock = tmp_path / "wayland-test"
    comp = FakeWaylandCompositor(
        sock,
        outputs=[
            {"name": "DP-3", "refresh_mhz": 200_000, "scale": 1},
            {"name": "eDP-1", "refresh_mhz": 165_000, "scale": 2},
        ],
    )
    comp.start()
    try:
        res = probe.NativeFrameProbe(sock, seconds=0.25).run()
        assert comp.client_disconnected.wait(timeout=2.0)
    finally:
        comp.stop()

    assert res["error"] == ""
    assert res["probe"] == "wayland"
    assert res["presentation_supported"] is True
    assert res["clock_id"] == 1
    assert set(res["monitors"]) == {"DP-3", "eDP-1"}

    dp = res["monitors"]["DP-3"]
    edp = res["monitors"]["eDP-1"]
    assert dp["refresh_ms"] == 5.0 and dp["compositor_refresh_ms"] == 5.0
    assert edp["refresh_ms"] == 6.061 and edp["compositor_refresh_ms"] == 6.061
    assert len(dp["presented_ms"]) >= 40 and all(v == 5.0 for v in dp["presented_ms"])
    assert len(edp["presented_ms"]) >= 35 and all(abs(v - 6.061) < 0.01 for v in edp["presented_ms"])
    assert dp["timings"]["presented"] >= 40 and dp["timings"]["untimed"] == 0 and dp["timings"]["aged"] == 0
    assert edp["timings"]["presented"] >= 35 and edp["timings"]["untimed"] == 0 and edp["timings"]["aged"] == 0
    assert dp["flags"]["hw_clock"] == dp["timings"]["presented"]
    assert dp["flags"]["vsync"] == dp["timings"]["presented"]
    assert res["max_object_id"] < 60, f"object IDs must recycle cleanly, reached {res['max_object_id']}"

    assert comp.shm_pool_sizes == [wl.SHM_POOL_SIZE]
    assert comp.shm_pixels == [bytes(32)]
    assert len(comp.layer_surfaces) == 2
    for info in comp.layer_surfaces.values():
        assert info["layer"] == wl.ZWLR_LAYER_SHELL_LAYER_OVERLAY
        assert info["namespace"] == probe.NAMESPACE
        assert info["size"] == (2, 2)
        assert info["exclusive_zone"] == -1
        assert info["keyboard_interactivity"] == wl.ZWLR_LAYER_SURFACE_KB_NONE
        assert comp.surface_input_regions[info["surface_id"]] == {"empty": True}
        assert comp.surface_opaque_regions[info["surface_id"]] == 0
    assert len(comp.destroyed_layer_surfaces) == 2
    assert len(comp.destroyed_surfaces) == 2
    assert len(comp.destroyed_buffers) == 4


def test_native_probe_handles_missing_wp_presentation_honestly(tmp_path):
    sock = tmp_path / "wayland-no-pres"
    comp = FakeWaylandCompositor(
        sock,
        outputs=[{"name": "DP-3", "refresh_mhz": 200_000}],
        advertise_presentation=False,
    )
    comp.start()
    try:
        res = probe.NativeFrameProbe(sock, seconds=0.15).run()
    finally:
        comp.stop()

    assert res["error"] == ""
    assert res["presentation_supported"] is False
    dp = res["monitors"]["DP-3"]
    assert len(dp["intervals_ms"]) >= 15
    assert dp["presented_ms"] == []
    assert dp["timings"]["presented"] == 0
    assert dp["timings"]["untimed"] >= 15


def test_native_probe_monitor_filter_and_xdg_output_v3_fallback(tmp_path):
    sock = tmp_path / "wayland-v3"
    comp = FakeWaylandCompositor(
        sock,
        outputs=[
            {"name": "DP-3", "refresh_mhz": 200_000},
            {"name": "eDP-1", "refresh_mhz": 165_000},
        ],
        output_version=3,
    )
    comp.start()
    try:
        res = probe.NativeFrameProbe(sock, seconds=0.12, monitors=["eDP-1"]).run()
    finally:
        comp.stop()

    assert res["error"] == ""
    assert list(res["monitors"]) == ["eDP-1"]
    assert len(comp.layer_surfaces) == 1
    assert res["monitors"]["eDP-1"]["timings"]["presented"] >= 15


def test_native_probe_handles_discarded_and_missing_hw_clock(tmp_path):
    sock = tmp_path / "wayland-discard"
    comp = FakeWaylandCompositor(
        sock,
        outputs=[{"name": "DP-3", "refresh_mhz": 200_000}],
        presentation_flags=wl.WP_PRESENTATION_FLAG_VSYNC,
        discard_every=5,
    )
    comp.start()
    try:
        res = probe.NativeFrameProbe(sock, seconds=0.18).run()
    finally:
        comp.stop()

    dp = res["monitors"]["DP-3"]
    assert dp["timings"]["discarded"] >= 3
    assert dp["timings"]["presented"] >= 20
    assert dp["flags"]["hw_clock"] == 0
    assert dp["flags"]["vsync"] == dp["timings"]["presented"]


def test_native_probe_missing_required_global_reports_error(tmp_path):
    sock = tmp_path / "wayland-no-layer"
    comp = FakeWaylandCompositor(
        sock,
        outputs=[{"name": "DP-3", "refresh_mhz": 200_000}],
        advertise_layer_shell=False,
    )
    comp.start()
    try:
        res = probe.NativeFrameProbe(sock, seconds=0.1).run()
    finally:
        comp.stop()

    assert "zwlr_layer_shell_v1" in res["error"]
    assert res["monitors"] == {}


def test_native_probe_subprocess_clean_sigterm_and_missing_display(tmp_path):
    sock = tmp_path / "wayland-sub"
    comp = FakeWaylandCompositor(
        sock,
        outputs=[{"name": "DP-3", "refresh_mhz": 200_000}],
    )
    comp.start()
    try:
        env = {
            "PATH": os.environ.get("PATH", "/usr/bin:/bin"),
            "XDG_RUNTIME_DIR": str(tmp_path),
            "WAYLAND_DISPLAY": sock.name,
        }
        proc = subprocess.Popen(
            [sys.executable, str(ROOT / "lib/kuwai_frameprobe.py"), "--seconds", "30", "--max-samples", "12"],
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        time.sleep(0.25)
        proc.send_signal(signal.SIGTERM)
        out, err = proc.communicate(timeout=3.0)
        assert proc.returncode == 0, err
        data = json.loads(out.strip())
        assert data["probe"] == "wayland" and data["error"] == ""
        dp = data["monitors"]["DP-3"]
        assert dp["truncated"] is True
        assert len(dp["presented_ms"]) == 12
        assert dp["stream"]["presented"]["count"] >= 20
        assert comp.client_disconnected.wait(timeout=2.0)
        assert len(comp.destroyed_layer_surfaces) == 1
    finally:
        comp.stop()

    no_disp = subprocess.run(
        [sys.executable, str(ROOT / "lib/kuwai_frameprobe.py"), "--seconds", "1"],
        env={"PATH": os.environ.get("PATH", "/usr/bin:/bin")},
        capture_output=True,
        text=True,
        timeout=5.0,
    )
    assert no_disp.returncode == 0
    err_data = json.loads(no_disp.stdout.strip())
    assert "WAYLAND_DISPLAY" in err_data["error"]
