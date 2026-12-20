"""Minimal native Wayland wire-protocol client for kuwai's frame probe.

Speaks core Wayland, wl_shm, zwlr_layer_shell_v1, wp_presentation and
zxdg_output_manager_v1 directly over the compositor Unix socket without
GTK, EGL, Vulkan or external bindings. Object IDs are recycled strictly
on wl_display.delete_id so client and compositor ID maps stay bounded."""
import array
import errno
import heapq
import os
import select
import socket
import struct
import time
from pathlib import Path

MAX_MSG_SIZE = 65536
SHM_POOL_SIZE = 4096

WL_DISPLAY_ID = 1
WL_DISPLAY_SYNC = 0
WL_DISPLAY_GET_REGISTRY = 1
WL_DISPLAY_EVT_ERROR = 0
WL_DISPLAY_EVT_DELETE_ID = 1

WL_REGISTRY_BIND = 0
WL_REGISTRY_EVT_GLOBAL = 0
WL_REGISTRY_EVT_GLOBAL_REMOVE = 1

WL_CALLBACK_EVT_DONE = 0

WL_COMPOSITOR_CREATE_SURFACE = 0
WL_COMPOSITOR_CREATE_REGION = 1

WL_REGION_DESTROY = 0

WL_SHM_CREATE_POOL = 0
WL_SHM_FORMAT_ARGB8888 = 0

WL_SHM_POOL_CREATE_BUFFER = 0
WL_SHM_POOL_DESTROY = 1

WL_BUFFER_DESTROY = 0
WL_BUFFER_EVT_RELEASE = 0

WL_SURFACE_DESTROY = 0
WL_SURFACE_ATTACH = 1
WL_SURFACE_DAMAGE = 2
WL_SURFACE_FRAME = 3
WL_SURFACE_SET_OPAQUE_REGION = 4
WL_SURFACE_SET_INPUT_REGION = 5
WL_SURFACE_COMMIT = 6
WL_SURFACE_DAMAGE_BUFFER = 9

WL_OUTPUT_RELEASE = 0
WL_OUTPUT_EVT_GEOMETRY = 0
WL_OUTPUT_EVT_MODE = 1
WL_OUTPUT_EVT_DONE = 2
WL_OUTPUT_EVT_SCALE = 3
WL_OUTPUT_EVT_NAME = 4
WL_OUTPUT_EVT_DESCRIPTION = 5
WL_OUTPUT_MODE_CURRENT = 0x1

ZWLR_LAYER_SHELL_GET_LAYER_SURFACE = 0
ZWLR_LAYER_SHELL_DESTROY = 1
ZWLR_LAYER_SHELL_LAYER_OVERLAY = 3

ZWLR_LAYER_SURFACE_SET_SIZE = 0
ZWLR_LAYER_SURFACE_SET_ANCHOR = 1
ZWLR_LAYER_SURFACE_SET_EXCLUSIVE_ZONE = 2
ZWLR_LAYER_SURFACE_SET_KEYBOARD_INTERACTIVITY = 4
ZWLR_LAYER_SURFACE_ACK_CONFIGURE = 6
ZWLR_LAYER_SURFACE_DESTROY = 7
ZWLR_LAYER_SURFACE_ANCHOR_TOP = 1
ZWLR_LAYER_SURFACE_ANCHOR_LEFT = 4
ZWLR_LAYER_SURFACE_KB_NONE = 0
ZWLR_LAYER_SURFACE_EVT_CONFIGURE = 0
ZWLR_LAYER_SURFACE_EVT_CLOSED = 1

WP_PRESENTATION_DESTROY = 0
WP_PRESENTATION_FEEDBACK = 1
WP_PRESENTATION_EVT_CLOCK_ID = 0

WP_PRESENTATION_FEEDBACK_EVT_SYNC_OUTPUT = 0
WP_PRESENTATION_FEEDBACK_EVT_PRESENTED = 1
WP_PRESENTATION_FEEDBACK_EVT_DISCARDED = 2

WP_PRESENTATION_FLAG_VSYNC = 0x1
WP_PRESENTATION_FLAG_HW_CLOCK = 0x2
WP_PRESENTATION_FLAG_HW_COMPLETION = 0x4
WP_PRESENTATION_FLAG_ZERO_COPY = 0x8
WP_PRESENTATION_FLAG_FIXED_RATE = 0x10
WP_PRESENTATION_FLAG_VARIABLE_RATE = 0x20

ZXDG_OUTPUT_MANAGER_DESTROY = 0
ZXDG_OUTPUT_MANAGER_GET_XDG_OUTPUT = 1
ZXDG_OUTPUT_DESTROY = 0
ZXDG_OUTPUT_EVT_DONE = 2
ZXDG_OUTPUT_EVT_NAME = 3


class WaylandError(RuntimeError):
    """Protocol or socket error on the Wayland connection."""


def socket_path_from_env(env=None):
    src = os.environ if env is None else env
    display = src.get("WAYLAND_DISPLAY", "")
    if not display:
        raise WaylandError("WAYLAND_DISPLAY is not set")
    p = Path(display)
    if p.is_absolute():
        return p
    runtime = src.get("XDG_RUNTIME_DIR", "")
    if not runtime:
        raise WaylandError("XDG_RUNTIME_DIR is not set")
    return Path(runtime) / display


def pack_string(text):
    raw = text.encode("utf-8") + b"\x00"
    pad = (-len(raw)) & 3
    return struct.pack("<I", len(raw)) + raw + (b"\x00" * pad)


def unpack_string(payload, offset=0):
    if offset + 4 > len(payload):
        raise WaylandError("truncated Wayland string length")
    length, = struct.unpack_from("<I", payload, offset)
    offset += 4
    if length == 0:
        return "", offset
    padded = (length + 3) & ~3
    if offset + padded > len(payload):
        raise WaylandError("truncated Wayland string body")
    text = bytes(payload[offset:offset + length - 1]).decode("utf-8", "replace")
    return text, offset + padded


def pack_msg(obj_id, opcode, payload=b""):
    size = 8 + len(payload)
    if size > MAX_MSG_SIZE or (size & 3) != 0:
        raise WaylandError(f"invalid Wayland message size {size}")
    return struct.pack("<II", obj_id, (size << 16) | (opcode & 0xFFFF)) + payload


def create_shm_memfd(pixel_bytes, size=SHM_POOL_SIZE):
    if len(pixel_bytes) > size:
        raise ValueError("pixel payload exceeds SHM pool size")
    fd = os.memfd_create("kuwai-frameprobe", getattr(os, "MFD_CLOEXEC", 0))
    try:
        os.ftruncate(fd, size)
        written = 0
        while written < len(pixel_bytes):
            n = os.pwrite(fd, pixel_bytes[written:], written)
            if n <= 0:
                raise OSError("short write to shm memfd")
            written += n
    except Exception:
        os.close(fd)
        raise
    return fd


class WaylandConnection:
    """Non-blocking Wayland Unix-socket connection with delete_id recycling."""

    def __init__(self, sock_path):
        self.sock_path = str(sock_path)
        sock_type = socket.SOCK_STREAM | getattr(socket, "SOCK_CLOEXEC", 0)
        self.sock = socket.socket(socket.AF_UNIX, sock_type)
        try:
            self.sock.connect(self.sock_path)
            self.sock.setblocking(False)
        except OSError as e:
            self.sock.close()
            raise WaylandError(f"cannot connect to Wayland display {self.sock_path}: {e}") from e
        self.next_id = 2
        self.max_id = 1
        self.free_ids = []
        self.live_ids = {WL_DISPLAY_ID}
        self.objects = {WL_DISPLAY_ID: ("wl_display", None)}
        self.send_buf = bytearray()
        self.recv_buf = bytearray()
        self.closed = False
        self.protocol_error = ""

    def fileno(self):
        return self.sock.fileno()

    def close(self):
        if not self.closed:
            self.closed = True
        try:
            self.sock.close()
        except OSError:
            pass

    def alloc_id(self, iface, data=None):
        if self.free_ids:
            obj_id = heapq.heappop(self.free_ids)
        else:
            obj_id = self.next_id
            self.next_id += 1
            if obj_id > self.max_id:
                self.max_id = obj_id
        self.live_ids.add(obj_id)
        self.objects[obj_id] = (iface, data)
        return obj_id

    def on_delete_id(self, obj_id):
        self.objects.pop(obj_id, None)
        if obj_id in self.live_ids and obj_id > WL_DISPLAY_ID:
            self.live_ids.remove(obj_id)
            heapq.heappush(self.free_ids, obj_id)

    def enqueue(self, obj_id, opcode, payload=b""):
        self.send_buf += pack_msg(obj_id, opcode, payload)

    def has_pending_write(self):
        return bool(self.send_buf)

    def flush_nonblocking(self):
        while self.send_buf:
            try:
                sent = self.sock.send(self.send_buf)
            except BlockingIOError:
                return False
            except InterruptedError:
                continue
            except OSError as e:
                if e.errno in (errno.EPIPE, errno.ECONNRESET, errno.EBADF):
                    self.closed = True
                    return True
                raise WaylandError(f"Wayland write failed: {e}") from e
            if sent <= 0:
                self.closed = True
                return True
            del self.send_buf[:sent]
        return True

    def flush_blocking(self, timeout_s=2.0):
        deadline = time.monotonic() + timeout_s
        poller = select.poll()
        poller.register(self.sock, select.POLLOUT)
        while self.send_buf and not self.closed:
            if self.flush_nonblocking():
                return
            rem_ms = max(1, int((deadline - time.monotonic()) * 1000))
            if time.monotonic() >= deadline:
                raise WaylandError("timed out flushing Wayland socket")
            try:
                poller.poll(rem_ms)
            except InterruptedError:
                continue

    def send_with_fd(self, obj_id, opcode, payload, fd, timeout_s=2.0):
        self.flush_blocking(timeout_s)
        msg = pack_msg(obj_id, opcode, payload)
        cmsg = [(socket.SOL_SOCKET, socket.SCM_RIGHTS, struct.pack("i", fd))]
        deadline = time.monotonic() + timeout_s
        poller = select.poll()
        poller.register(self.sock, select.POLLOUT)
        while True:
            try:
                sent = self.sock.sendmsg([msg], cmsg)
                break
            except BlockingIOError:
                if time.monotonic() >= deadline:
                    raise WaylandError("timed out sending fd over Wayland socket")
                rem_ms = max(1, int((deadline - time.monotonic()) * 1000))
                try:
                    poller.poll(rem_ms)
                except InterruptedError:
                    continue
            except InterruptedError:
                continue
            except OSError as e:
                raise WaylandError(f"Wayland sendmsg failed: {e}") from e
        if sent < len(msg):
            self.send_buf += msg[sent:]
            self.flush_blocking(max(0.1, deadline - time.monotonic()))

    def _close_ancillary_fds(self, ancdata):
        for cmsg_level, cmsg_type, cmsg_data in ancdata:
            if cmsg_level == socket.SOL_SOCKET and cmsg_type == socket.SCM_RIGHTS:
                fds = array.array("i")
                usable = len(cmsg_data) - (len(cmsg_data) % fds.itemsize)
                fds.frombytes(cmsg_data[:usable])
                for fd in fds:
                    try:
                        os.close(fd)
                    except OSError:
                        pass

    def read_and_dispatch(self, dispatch_fn):
        while not self.closed:
            try:
                data, ancdata, _, _ = self.sock.recvmsg(16384, socket.CMSG_SPACE(64))
            except BlockingIOError:
                break
            except InterruptedError:
                continue
            except OSError as e:
                if e.errno in (errno.ECONNRESET, errno.EPIPE, errno.EBADF):
                    self.closed = True
                    break
                raise WaylandError(f"Wayland read failed: {e}") from e
            if ancdata:
                self._close_ancillary_fds(ancdata)
            if not data:
                self.closed = True
                break
            self.recv_buf += data
        count = 0
        pos = 0
        buf_len = len(self.recv_buf)
        while buf_len - pos >= 8:
            obj_id, word = struct.unpack_from("<II", self.recv_buf, pos)
            size = word >> 16
            opcode = word & 0xFFFF
            if size < 8 or size > MAX_MSG_SIZE or (size & 3) != 0:
                raise WaylandError(f"malformed Wayland event header size={size} obj={obj_id} op={opcode}")
            if buf_len - pos < size:
                break
            payload = bytes(self.recv_buf[pos + 8:pos + size])
            pos += size
            count += 1
            if obj_id == WL_DISPLAY_ID:
                if opcode == WL_DISPLAY_EVT_ERROR:
                    target_id, code = struct.unpack_from("<II", payload, 0)
                    msg, _ = unpack_string(payload, 8)
                    self.protocol_error = f"wl_display error {code} on object {target_id}: {msg}"
                    self.closed = True
                    raise WaylandError(self.protocol_error)
                if opcode == WL_DISPLAY_EVT_DELETE_ID:
                    deleted_id, = struct.unpack_from("<I", payload, 0)
                    self.on_delete_id(deleted_id)
            dispatch_fn(obj_id, opcode, payload)
        if pos:
            del self.recv_buf[:pos]
        return count

    def bind(self, registry_id, global_name, iface, version, data=None):
        new_id = self.alloc_id(iface, data)
        payload = struct.pack("<I", global_name) + pack_string(iface) + struct.pack("<II", version, new_id)
        self.enqueue(registry_id, WL_REGISTRY_BIND, payload)
        return new_id

    def roundtrip(self, dispatch_fn, timeout_s=5.0):
        done = [False]
        cb_id = self.alloc_id("wl_callback", ("sync", done))
        self.enqueue(WL_DISPLAY_ID, WL_DISPLAY_SYNC, struct.pack("<I", cb_id))
        deadline = time.monotonic() + timeout_s
        poller = select.poll()

        def wrapped(obj_id, opcode, payload):
            if obj_id == cb_id and opcode == WL_CALLBACK_EVT_DONE:
                done[0] = True
                return
            dispatch_fn(obj_id, opcode, payload)

        while not done[0] and not self.closed:
            self.flush_nonblocking()
            if self.closed:
                break
            mask = select.POLLIN | (select.POLLOUT if self.has_pending_write() else 0)
            poller.register(self.sock, mask)
            rem = deadline - time.monotonic()
            if rem <= 0:
                raise WaylandError("Wayland roundtrip timed out")
            try:
                events = poller.poll(max(1, int(rem * 1000)))
            except InterruptedError:
                continue
            for _, revents in events:
                if revents & select.POLLOUT:
                    self.flush_nonblocking()
                if revents & (select.POLLIN | select.POLLHUP | select.POLLERR):
                    self.read_and_dispatch(wrapped)
        if not done[0]:
            raise WaylandError("Wayland display disconnected during roundtrip")
