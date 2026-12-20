"""Frame pacing on every screen via native Wayland wp_presentation feedback.

Creates one transparent, input-passive 2x2 overlay layer surface per output
(zwlr_layer_shell_v1, namespace kuwai.frameprobe, keyboard interactivity none,
empty wl_region input region, two constant 2x2 ARGB8888 wl_shm buffers) with
no GTK, EGL, Vulkan or GPU swapchain in the client. Each output runs its own
wl_surface.frame and wp_presentation.feedback cycle on a single non-blocking
poll loop so mixed-refresh outputs (for example 200 Hz + 165 Hz) never stall
one another.

Resource use is strictly bounded: one 4096-byte memfd closed after pool
creation, object IDs recycled via wl_display.delete_id, per-output in-flight
feedback cap, bounded refresh histogram, and capped raw interval arrays backed
by exact O(1) full-run streaming totals. Parent-death signal (PR_SET_PDEATHSIG)
plus clean Wayland surface teardown ensure no helper or surface is left behind.

Runs for --seconds or until SIGTERM/SIGINT/SIGHUP, then prints one JSON object:
{"probe": "wayland", "presentation_supported": true, "clock_id": 1,
 "max_object_id": 24, "monitors": {"DP-3": {...}}, "error": ""}."""
import argparse
import array
import collections
import ctypes
import gc
import json
import os
import select
import signal
import struct
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kuwai_frameprobe_wl as wl

NAMESPACE = "kuwai.frameprobe"
EDGE = 2
STRIDE = EDGE * 4
BUFFER_SIZE = STRIDE * EDGE
PIXEL_PAIR = bytes(2 * BUFFER_SIZE)
STALL_US = 1_000_000
OVER_50MS_US = 50_000
DEFAULT_MAX_SAMPLES = 120_000
DEFAULT_MAX_PENDING = 64
MAX_REFRESH_BUCKETS = 256
FEEDBACK_TIMEOUT_NS = 2_000_000_000
DRAIN_GRACE_S = 0.1
PR_SET_PDEATHSIG = 1


def arm_pdeathsig(expected_ppid=0):
    """Ask the Linux kernel to send SIGTERM if our parent process exits."""
    ppid_before = expected_ppid or os.getppid()
    try:
        libc = ctypes.CDLL(None, use_errno=True)
        libc.prctl.argtypes = [ctypes.c_int, ctypes.c_ulong, ctypes.c_ulong, ctypes.c_ulong, ctypes.c_ulong]
        libc.prctl.restype = ctypes.c_int
        libc.prctl(PR_SET_PDEATHSIG, signal.SIGTERM, 0, 0, 0)
    except (OSError, AttributeError):
        return True
    return os.getppid() == ppid_before


class IntervalStream:
    """Bounded interval buffer with exact O(1) full-run pacing accumulators."""

    def __init__(self, max_samples=DEFAULT_MAX_SAMPLES):
        self.max_samples = max(0, int(max_samples))
        self.samples = array.array("I")
        self.count = 0
        self.dropped = 0
        self.sum_us = 0
        self.covered_us = 0
        self.blank = 0
        self.blank_us = 0
        self.max_us = 0
        self.over_50ms = 0
        self.missed = 0

    def add(self, delta_us, refresh_us=0.0):
        if delta_us <= 0:
            return
        self.count += 1
        self.sum_us += delta_us
        if delta_us > self.max_us:
            self.max_us = delta_us
        if delta_us > OVER_50MS_US:
            self.over_50ms += 1
        if delta_us <= STALL_US:
            self.covered_us += delta_us
            if refresh_us > 0:
                miss = round(delta_us / refresh_us) - 1
                if miss > 0:
                    self.missed += miss
        else:
            self.blank += 1
            self.blank_us += delta_us
        if len(self.samples) < self.max_samples:
            self.samples.append(min(delta_us, 0xFFFFFFFF))
        else:
            self.dropped += 1

    def to_ms_list(self):
        return [round(v / 1000.0, 3) for v in self.samples]

    def summary(self):
        return {
            "count": self.count,
            "dropped": self.dropped,
            "sum_ms": round(self.sum_us / 1000.0, 3),
            "covered_ms": round(self.covered_us / 1000.0, 3),
            "blank": self.blank,
            "blank_ms": round(self.blank_us / 1000.0, 3),
            "longest_ms": round(self.max_us / 1000.0, 3),
            "over_50ms": self.over_50ms,
            "missed": self.missed,
        }


def weighted_median_ms(refresh_counts):
    total = sum(refresh_counts.values())
    if total <= 0:
        return 0.0
    mid = total // 2
    seen = 0
    for us, n in sorted(refresh_counts.items()):
        seen += n
        if seen > mid:
            return round(us / 1000.0, 3)
    return 0.0


class OutputState:
    """Per-output state for frame callbacks and wp_presentation feedbacks."""

    def __init__(self, global_name, output_id, version, fallback_name, max_samples=DEFAULT_MAX_SAMPLES,
                 max_pending=DEFAULT_MAX_PENDING):
        self.global_name = global_name
        self.output_id = output_id
        self.version = version
        self.name = fallback_name
        self.xdg_output_id = 0
        self.refresh_mhz = 0
        self.scale = 1
        self.surface_id = 0
        self.layer_surface_id = 0
        self.buf_ids = ()
        self.configured = False
        self.closed = False
        self.flip = 0
        self.commit_seq = 0
        self.pending_frame_cb_id = 0
        self.pending_feedbacks = {}
        self.expired_feedbacks = set()
        self.max_samples = max_samples
        self.max_pending = max(1, int(max_pending))
        self.started_ns = 0
        self.prev_cb_ns = 0
        self.prev_presented_ns = 0
        self.callbacks = IntervalStream(max_samples)
        self.presented = IntervalStream(max_samples)
        self.timings = {"presented": 0, "discarded": 0, "untimed": 0, "aged": 0}
        self.flags = {"vsync": 0, "hw_clock": 0, "hw_completion": 0, "zero_copy": 0}
        self.sync_output_mismatches = 0
        self.refresh_counts = collections.Counter()
        self.latest_refresh_us = 0.0

    def refresh_ms(self):
        return round(1e6 / self.refresh_mhz, 3) if self.refresh_mhz > 0 else 0.0

    def effective_refresh_us(self):
        if self.latest_refresh_us > 0:
            return self.latest_refresh_us
        return (1e9 / self.refresh_mhz) if self.refresh_mhz > 0 else 0.0

    def on_frame_callback(self, now_ns):
        if not self.started_ns:
            self.started_ns = now_ns
        if self.prev_cb_ns > 0 and now_ns > self.prev_cb_ns:
            delta_us = (now_ns - self.prev_cb_ns + 500) // 1000
            self.callbacks.add(delta_us, self.effective_refresh_us())
        self.prev_cb_ns = now_ns
        self.pending_frame_cb_id = 0
        self.expire_stale_feedbacks(now_ns)

    def can_track_feedback(self):
        return len(self.pending_feedbacks) + len(self.expired_feedbacks) < self.max_pending

    def record_feedback_aged(self):
        self.timings["aged"] += 1
        self.prev_presented_ns = 0

    def expire_stale_feedbacks(self, now_ns):
        if not self.pending_feedbacks:
            return
        stale = [
            fb_id for fb_id, (seq, submit_ns, _) in self.pending_feedbacks.items()
            if (self.commit_seq - seq) >= self.max_pending or (now_ns - submit_ns) >= FEEDBACK_TIMEOUT_NS
        ]
        for fb_id in stale:
            self.pending_feedbacks.pop(fb_id, None)
            self.expired_feedbacks.add(fb_id)
            self.record_feedback_aged()

    def on_sync_output(self, fb_id, sync_output_id):
        entry = self.pending_feedbacks.get(fb_id)
        if entry is not None:
            entry[2] = sync_output_id

    def on_presented(self, fb_id, tv_sec_hi, tv_sec_lo, tv_nsec, refresh_ns, flags):
        if fb_id in self.expired_feedbacks:
            return
        entry = self.pending_feedbacks.pop(fb_id, None)
        if entry is None:
            return
        sync_output_id = entry[2]
        if sync_output_id and sync_output_id != self.output_id:
            self.sync_output_mismatches += 1
        ts_ns = ((tv_sec_hi << 32) | tv_sec_lo) * 1_000_000_000 + tv_nsec
        if ts_ns <= 0:
            self.timings["untimed"] += 1
            self.prev_presented_ns = 0
            return
        self.timings["presented"] += 1
        if flags & wl.WP_PRESENTATION_FLAG_VSYNC:
            self.flags["vsync"] += 1
        if flags & wl.WP_PRESENTATION_FLAG_HW_CLOCK:
            self.flags["hw_clock"] += 1
        if flags & wl.WP_PRESENTATION_FLAG_HW_COMPLETION:
            self.flags["hw_completion"] += 1
        if flags & wl.WP_PRESENTATION_FLAG_ZERO_COPY:
            self.flags["zero_copy"] += 1
        if refresh_ns > 0:
            ref_us = (refresh_ns + 500) // 1000
            if ref_us > 0:
                self.latest_refresh_us = float(ref_us)
                if ref_us in self.refresh_counts or len(self.refresh_counts) < MAX_REFRESH_BUCKETS:
                    self.refresh_counts[ref_us] += 1
        if self.prev_presented_ns > 0 and ts_ns > self.prev_presented_ns:
            delta_us = (ts_ns - self.prev_presented_ns + 500) // 1000
            self.presented.add(delta_us, self.effective_refresh_us())
        self.prev_presented_ns = ts_ns

    def on_discarded(self, fb_id):
        if fb_id in self.expired_feedbacks:
            return
        if self.pending_feedbacks.pop(fb_id, None) is None:
            return
        self.timings["discarded"] += 1

    def on_delete_id(self, obj_id):
        self.expired_feedbacks.discard(obj_id)

    def finish(self, ended_ns, probe_started_ns):
        if self.pending_feedbacks:
            self.timings["aged"] += len(self.pending_feedbacks)
            self.pending_feedbacks.clear()
            self.prev_presented_ns = 0
        base = self.started_ns or probe_started_ns
        seconds = round(max(0, ended_ns - base) / 1e9, 3) if base and ended_ns >= base else 0.0
        truncated = bool(self.callbacks.dropped or self.presented.dropped)
        out = {
            "refresh_ms": self.refresh_ms(),
            "scale": float(self.scale),
            "seconds": seconds,
            "intervals_ms": self.callbacks.to_ms_list(),
            "presented_ms": self.presented.to_ms_list(),
            "timings": dict(self.timings),
            "flags": dict(self.flags),
            "compositor_refresh_ms": weighted_median_ms(self.refresh_counts),
            "sync_output_mismatches": self.sync_output_mismatches,
            "truncated": truncated,
            "max_samples": self.max_samples,
        }
        if truncated:
            out["stream"] = {
                "callbacks": self.callbacks.summary(),
                "presented": self.presented.summary(),
            }
        return out


class NativeFrameProbe:
    """Native Wayland presentation-feedback probe across all matching outputs."""

    def __init__(self, sock_path, seconds=60.0, monitors=None, max_samples=DEFAULT_MAX_SAMPLES,
                 max_pending=DEFAULT_MAX_PENDING, drain_grace_s=DRAIN_GRACE_S):
        self.sock_path = sock_path
        self.seconds = max(0.01, float(seconds))
        self.monitor_filter = set(monitors or ())
        self.max_samples = max_samples
        self.max_pending = max_pending
        self.drain_grace_s = max(0.0, float(drain_grace_s))
        self.conn = None
        self.registry_id = 0
        self.compositor_id = 0
        self.compositor_version = 0
        self.shm_id = 0
        self.layer_shell_id = 0
        self.layer_shell_version = 0
        self.presentation_id = 0
        self.presentation_version = 0
        self.clock_id = None
        self.xdg_output_mgr_id = 0
        self.outputs = []
        self.active_outputs = []
        self.output_by_id = {}
        self.stop_requested = False

    def _on_global(self, name, iface, version):
        if iface == "wl_compositor" and not self.compositor_id:
            self.compositor_version = min(version, 4)
            self.compositor_id = self.conn.bind(self.registry_id, name, iface, self.compositor_version)
        elif iface == "wl_shm" and not self.shm_id:
            self.shm_id = self.conn.bind(self.registry_id, name, iface, 1)
        elif iface == "zwlr_layer_shell_v1" and not self.layer_shell_id:
            self.layer_shell_version = min(version, 4)
            self.layer_shell_id = self.conn.bind(self.registry_id, name, iface, self.layer_shell_version)
        elif iface == "wp_presentation" and not self.presentation_id:
            self.presentation_version = min(version, 3)
            self.presentation_id = self.conn.bind(self.registry_id, name, iface, self.presentation_version)
        elif iface == "zxdg_output_manager_v1" and not self.xdg_output_mgr_id:
            self.xdg_output_mgr_id = self.conn.bind(self.registry_id, name, iface, min(version, 3))
        elif iface == "wl_output":
            ver = min(version, 4)
            fallback = f"output-{len(self.outputs)}"
            out = OutputState(name, 0, ver, fallback, self.max_samples, self.max_pending)
            out.output_id = self.conn.bind(self.registry_id, name, iface, ver, out)
            self.outputs.append(out)
            self.output_by_id[out.output_id] = out

    def _commit_frame(self, out, now_ns):
        if out.closed or self.stop_requested or self.conn.closed:
            return
        buf_id = out.buf_ids[out.flip]
        out.flip ^= 1
        out.commit_seq += 1
        self.conn.enqueue(out.surface_id, wl.WL_SURFACE_ATTACH, struct.pack("<Iii", buf_id, 0, 0))
        if self.compositor_version >= 4:
            self.conn.enqueue(out.surface_id, wl.WL_SURFACE_DAMAGE_BUFFER, struct.pack("<iiii", 0, 0, EDGE, EDGE))
        else:
            self.conn.enqueue(out.surface_id, wl.WL_SURFACE_DAMAGE, struct.pack("<iiii", 0, 0, EDGE, EDGE))
        cb_id = self.conn.alloc_id("wl_callback", ("frame", out))
        out.pending_frame_cb_id = cb_id
        self.conn.enqueue(out.surface_id, wl.WL_SURFACE_FRAME, struct.pack("<I", cb_id))
        if self.presentation_id:
            if out.can_track_feedback():
                fb_id = self.conn.alloc_id("wp_presentation_feedback", out)
                out.pending_feedbacks[fb_id] = [out.commit_seq, now_ns, 0]
                self.conn.enqueue(self.presentation_id, wl.WP_PRESENTATION_FEEDBACK,
                                  struct.pack("<II", out.surface_id, fb_id))
            else:
                out.record_feedback_aged()
        else:
            out.timings["untimed"] += 1
        self.conn.enqueue(out.surface_id, wl.WL_SURFACE_COMMIT)

    def _dispatch(self, obj_id, opcode, payload):
        if obj_id == wl.WL_DISPLAY_ID:
            if opcode == wl.WL_DISPLAY_EVT_DELETE_ID:
                deleted_id, = struct.unpack_from("<I", payload, 0)
                for out in self.active_outputs:
                    out.on_delete_id(deleted_id)
            return
        entry = self.conn.objects.get(obj_id)
        if entry is None:
            return
        iface, data = entry
        if iface == "wl_registry":
            if opcode == wl.WL_REGISTRY_EVT_GLOBAL:
                gname, = struct.unpack_from("<I", payload, 0)
                giface, off = wl.unpack_string(payload, 4)
                gver, = struct.unpack_from("<I", payload, off)
                self._on_global(gname, giface, gver)
        elif iface == "wl_output":
            if opcode == wl.WL_OUTPUT_EVT_MODE:
                flags, _, _, refresh = struct.unpack_from("<Iiii", payload, 0)
                if flags & wl.WL_OUTPUT_MODE_CURRENT and refresh > 0:
                    data.refresh_mhz = refresh
            elif opcode == wl.WL_OUTPUT_EVT_SCALE:
                factor, = struct.unpack_from("<i", payload, 0)
                if factor > 0:
                    data.scale = factor
            elif opcode == wl.WL_OUTPUT_EVT_NAME:
                name, _ = wl.unpack_string(payload, 0)
                if name:
                    data.name = name
        elif iface == "zxdg_output_v1":
            if opcode == wl.ZXDG_OUTPUT_EVT_NAME:
                name, _ = wl.unpack_string(payload, 0)
                if name and data.name.startswith("output-"):
                    data.name = name
        elif iface == "wp_presentation":
            if opcode == wl.WP_PRESENTATION_EVT_CLOCK_ID:
                self.clock_id, = struct.unpack_from("<I", payload, 0)
        elif iface == "zwlr_layer_surface_v1":
            if opcode == wl.ZWLR_LAYER_SURFACE_EVT_CONFIGURE:
                serial, _, _ = struct.unpack_from("<III", payload, 0)
                self.conn.enqueue(obj_id, wl.ZWLR_LAYER_SURFACE_ACK_CONFIGURE, struct.pack("<I", serial))
                was_configured = data.configured
                data.configured = True
                if (not was_configured or not data.pending_frame_cb_id) and not self.stop_requested:
                    self._commit_frame(data, time.monotonic_ns())
            elif opcode == wl.ZWLR_LAYER_SURFACE_EVT_CLOSED:
                data.closed = True
        elif iface == "wl_callback":
            if opcode == wl.WL_CALLBACK_EVT_DONE and data and data[0] == "frame":
                out = data[1]
                now_ns = time.monotonic_ns()
                out.on_frame_callback(now_ns)
                self._commit_frame(out, now_ns)
        elif iface == "wp_presentation_feedback":
            if opcode == wl.WP_PRESENTATION_FEEDBACK_EVT_SYNC_OUTPUT:
                sync_out_id, = struct.unpack_from("<I", payload, 0)
                data.on_sync_output(obj_id, sync_out_id)
            elif opcode == wl.WP_PRESENTATION_FEEDBACK_EVT_PRESENTED:
                sec_hi, sec_lo, nsec, refresh_ns, _, _, flags = struct.unpack_from("<IIIIIII", payload, 0)
                data.on_presented(obj_id, sec_hi, sec_lo, nsec, refresh_ns, flags)
            elif opcode == wl.WP_PRESENTATION_FEEDBACK_EVT_DISCARDED:
                data.on_discarded(obj_id)

    def _setup_surfaces(self):
        memfd = wl.create_shm_memfd(PIXEL_PAIR, wl.SHM_POOL_SIZE)
        pool_id = self.conn.alloc_id("wl_shm_pool")
        try:
            self.conn.send_with_fd(
                self.shm_id,
                wl.WL_SHM_CREATE_POOL,
                struct.pack("<Ii", pool_id, wl.SHM_POOL_SIZE),
                memfd,
            )
        finally:
            os.close(memfd)
        for out in self.active_outputs:
            b0 = self.conn.alloc_id("wl_buffer", out)
            b1 = self.conn.alloc_id("wl_buffer", out)
            self.conn.enqueue(pool_id, wl.WL_SHM_POOL_CREATE_BUFFER,
                              struct.pack("<IiiiiI", b0, 0, EDGE, EDGE, STRIDE, wl.WL_SHM_FORMAT_ARGB8888))
            self.conn.enqueue(pool_id, wl.WL_SHM_POOL_CREATE_BUFFER,
                              struct.pack("<IiiiiI", b1, BUFFER_SIZE, EDGE, EDGE, STRIDE, wl.WL_SHM_FORMAT_ARGB8888))
            out.buf_ids = (b0, b1)
            out.surface_id = self.conn.alloc_id("wl_surface", out)
            self.conn.enqueue(self.compositor_id, wl.WL_COMPOSITOR_CREATE_SURFACE, struct.pack("<I", out.surface_id))
            region_id = self.conn.alloc_id("wl_region")
            self.conn.enqueue(self.compositor_id, wl.WL_COMPOSITOR_CREATE_REGION, struct.pack("<I", region_id))
            self.conn.enqueue(out.surface_id, wl.WL_SURFACE_SET_INPUT_REGION, struct.pack("<I", region_id))
            self.conn.enqueue(region_id, wl.WL_REGION_DESTROY)
            self.conn.enqueue(out.surface_id, wl.WL_SURFACE_SET_OPAQUE_REGION, struct.pack("<I", 0))
            out.layer_surface_id = self.conn.alloc_id("zwlr_layer_surface_v1", out)
            ls_payload = (
                struct.pack("<IIII", out.layer_surface_id, out.surface_id, out.output_id,
                            wl.ZWLR_LAYER_SHELL_LAYER_OVERLAY)
                + wl.pack_string(NAMESPACE)
            )
            self.conn.enqueue(self.layer_shell_id, wl.ZWLR_LAYER_SHELL_GET_LAYER_SURFACE, ls_payload)
            self.conn.enqueue(out.layer_surface_id, wl.ZWLR_LAYER_SURFACE_SET_SIZE, struct.pack("<II", EDGE, EDGE))
            anchor = wl.ZWLR_LAYER_SURFACE_ANCHOR_TOP | wl.ZWLR_LAYER_SURFACE_ANCHOR_LEFT
            self.conn.enqueue(out.layer_surface_id, wl.ZWLR_LAYER_SURFACE_SET_ANCHOR, struct.pack("<I", anchor))
            self.conn.enqueue(out.layer_surface_id, wl.ZWLR_LAYER_SURFACE_SET_EXCLUSIVE_ZONE, struct.pack("<i", -1))
            self.conn.enqueue(out.layer_surface_id, wl.ZWLR_LAYER_SURFACE_SET_KEYBOARD_INTERACTIVITY,
                              struct.pack("<I", wl.ZWLR_LAYER_SURFACE_KB_NONE))
            self.conn.enqueue(out.surface_id, wl.WL_SURFACE_COMMIT)
        self.conn.enqueue(pool_id, wl.WL_SHM_POOL_DESTROY)
        self.conn.flush_nonblocking()

    def _teardown(self):
        if self.conn is None or self.conn.closed:
            return
        for out in self.active_outputs:
            if out.layer_surface_id:
                self.conn.enqueue(out.layer_surface_id, wl.ZWLR_LAYER_SURFACE_DESTROY)
                out.layer_surface_id = 0
            if out.surface_id:
                self.conn.enqueue(out.surface_id, wl.WL_SURFACE_DESTROY)
                out.surface_id = 0
            for bid in out.buf_ids:
                self.conn.enqueue(bid, wl.WL_BUFFER_DESTROY)
            out.buf_ids = ()
        for out in self.outputs:
            if out.xdg_output_id:
                self.conn.enqueue(out.xdg_output_id, wl.ZXDG_OUTPUT_DESTROY)
                out.xdg_output_id = 0
            if out.output_id and out.version >= 3:
                self.conn.enqueue(out.output_id, wl.WL_OUTPUT_RELEASE)
                out.output_id = 0
        if self.presentation_id:
            self.conn.enqueue(self.presentation_id, wl.WP_PRESENTATION_DESTROY)
            self.presentation_id = 0
        if self.layer_shell_id and self.layer_shell_version >= 3:
            self.conn.enqueue(self.layer_shell_id, wl.ZWLR_LAYER_SHELL_DESTROY)
            self.layer_shell_id = 0
        if self.xdg_output_mgr_id:
            self.conn.enqueue(self.xdg_output_mgr_id, wl.ZXDG_OUTPUT_MANAGER_DESTROY)
            self.xdg_output_mgr_id = 0
        try:
            self.conn.flush_blocking(0.2)
        except wl.WaylandError:
            pass
        self.conn.close()

    def _drain_pending_feedbacks(self, wake_rfd):
        if self.drain_grace_s <= 0 or self.conn.closed:
            return
        if not any(out.pending_feedbacks for out in self.active_outputs):
            return
        poller = select.poll()
        poller.register(self.conn.fileno(), select.POLLIN)
        if wake_rfd is not None:
            poller.register(wake_rfd, select.POLLIN)
        deadline = time.monotonic() + self.drain_grace_s
        while not self.conn.closed and any(out.pending_feedbacks for out in self.active_outputs):
            self.conn.flush_nonblocking()
            rem = deadline - time.monotonic()
            if rem <= 0:
                break
            mask = select.POLLIN | (select.POLLOUT if self.conn.has_pending_write() else 0)
            poller.register(self.conn.fileno(), mask)
            try:
                events = poller.poll(max(1, int(rem * 1000)))
            except InterruptedError:
                continue
            for fd, revents in events:
                if wake_rfd is not None and fd == wake_rfd:
                    try:
                        os.read(wake_rfd, 64)
                    except OSError:
                        pass
                    return
                if revents & select.POLLOUT:
                    self.conn.flush_nonblocking()
                if revents & (select.POLLIN | select.POLLHUP | select.POLLERR):
                    self.conn.read_and_dispatch(self._dispatch)

    def run(self, wake_rfd=None):
        result = {
            "probe": "wayland",
            "presentation_supported": False,
            "clock_id": None,
            "max_object_id": 1,
            "monitors": {},
            "error": "",
        }
        gc_was_enabled = gc.isenabled()
        try:
            self.conn = wl.WaylandConnection(self.sock_path)
            self.registry_id = self.conn.alloc_id("wl_registry")
            self.conn.enqueue(wl.WL_DISPLAY_ID, wl.WL_DISPLAY_GET_REGISTRY, struct.pack("<I", self.registry_id))
            self.conn.roundtrip(self._dispatch)
            missing = [
                name for name, oid in (
                    ("wl_compositor", self.compositor_id),
                    ("wl_shm", self.shm_id),
                    ("zwlr_layer_shell_v1", self.layer_shell_id),
                ) if not oid
            ]
            if missing:
                result["error"] = "compositor lacks required Wayland globals: " + ", ".join(missing)
                return result
            if not self.outputs:
                result["error"] = "compositor reported no wl_output globals"
                return result
            if self.xdg_output_mgr_id:
                for out in self.outputs:
                    if out.version < 4:
                        out.xdg_output_id = self.conn.alloc_id("zxdg_output_v1", out)
                        self.conn.enqueue(
                            self.xdg_output_mgr_id,
                            wl.ZXDG_OUTPUT_MANAGER_GET_XDG_OUTPUT,
                            struct.pack("<II", out.xdg_output_id, out.output_id),
                        )
            self.conn.roundtrip(self._dispatch)
            result["presentation_supported"] = bool(self.presentation_id)
            result["clock_id"] = self.clock_id
            self.active_outputs = [
                out for out in self.outputs
                if not self.monitor_filter or out.name in self.monitor_filter
            ]
            if not self.active_outputs:
                result["error"] = "no monitor matched"
                return result
            self._setup_surfaces()
            probe_started_ns = time.monotonic_ns()
            deadline_ns = probe_started_ns + int(self.seconds * 1e9)
            poller = select.poll()
            if wake_rfd is not None:
                poller.register(wake_rfd, select.POLLIN)
            gc.disable()
            while not self.stop_requested and not self.conn.closed:
                if all(out.closed for out in self.active_outputs):
                    break
                self.conn.flush_nonblocking()
                if self.conn.closed:
                    break
                now_ns = time.monotonic_ns()
                rem_ns = deadline_ns - now_ns
                if rem_ns <= 0:
                    break
                mask = select.POLLIN | (select.POLLOUT if self.conn.has_pending_write() else 0)
                poller.register(self.conn.fileno(), mask)
                timeout_ms = max(1, min(100, int((rem_ns + 999_999) // 1_000_000)))
                try:
                    events = poller.poll(timeout_ms)
                except InterruptedError:
                    continue
                for fd, revents in events:
                    if wake_rfd is not None and fd == wake_rfd:
                        try:
                            os.read(wake_rfd, 64)
                        except OSError:
                            pass
                        self.stop_requested = True
                        break
                    if revents & select.POLLOUT:
                        self.conn.flush_nonblocking()
                    if revents & (select.POLLIN | select.POLLHUP | select.POLLERR):
                        self.conn.read_and_dispatch(self._dispatch)
            capture_ended_ns = time.monotonic_ns()
            self.stop_requested = True
            self._drain_pending_feedbacks(wake_rfd)
            for out in self.active_outputs:
                result["monitors"][out.name] = out.finish(capture_ended_ns, probe_started_ns)
            result["max_object_id"] = self.conn.max_id
            if self.conn.protocol_error:
                result["error"] = self.conn.protocol_error
        except wl.WaylandError as e:
            result["error"] = str(e)
            if self.active_outputs:
                ended_ns = time.monotonic_ns()
                for out in self.active_outputs:
                    result["monitors"][out.name] = out.finish(ended_ns, out.started_ns or ended_ns)
            if self.conn is not None:
                result["max_object_id"] = self.conn.max_id
        finally:
            if gc_was_enabled:
                gc.enable()
            self._teardown()
        return result


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--seconds", type=float, default=60.0)
    ap.add_argument("--monitor", action="append", default=[])
    ap.add_argument("--max-samples", type=int, default=DEFAULT_MAX_SAMPLES)
    ap.add_argument("--max-pending", type=int, default=DEFAULT_MAX_PENDING)
    ap.add_argument("--parent-pid", type=int, default=0)
    args = ap.parse_args(argv)

    if not arm_pdeathsig(args.parent_pid):
        return 0

    try:
        sock_path = wl.socket_path_from_env()
    except wl.WaylandError as e:
        print(json.dumps({
            "probe": "wayland",
            "presentation_supported": False,
            "clock_id": None,
            "max_object_id": 1,
            "monitors": {},
            "error": str(e),
        }))
        sys.stdout.flush()
        return 0

    if hasattr(os, "pipe2"):
        rfd, wfd = os.pipe2(os.O_NONBLOCK | os.O_CLOEXEC)
    else:
        rfd, wfd = os.pipe()
        os.set_blocking(rfd, False)
        os.set_blocking(wfd, False)
    probe = NativeFrameProbe(
        sock_path,
        seconds=args.seconds,
        monitors=args.monitor,
        max_samples=args.max_samples,
        max_pending=args.max_pending,
    )

    def handle_stop(*_):
        probe.stop_requested = True

    prev_wakeup = signal.set_wakeup_fd(wfd, warn_on_full_buffer=False)
    prev_handlers = {}
    for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        prev_handlers[sig] = signal.signal(sig, handle_stop)
    prev_pipe = signal.signal(signal.SIGPIPE, signal.SIG_IGN)
    try:
        result = probe.run(wake_rfd=rfd)
    finally:
        signal.set_wakeup_fd(prev_wakeup)
        for sig, h in prev_handlers.items():
            signal.signal(sig, h)
        signal.signal(signal.SIGPIPE, prev_pipe)
        for fd in (rfd, wfd):
            try:
                os.close(fd)
            except OSError:
                pass
    print(json.dumps(result))
    sys.stdout.flush()
    return 0


if __name__ == "__main__":
    sys.exit(main())
