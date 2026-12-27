#!/usr/bin/env python3
"""A known-position Wayland test surface that reports the pointer it receives.

Maps one wlr-layer-shell surface on a named output at an exact logical
position (anchored top-left, exclusive zone -1 so no panel's zone moves it),
then prints one JSON line per event to stdout: "ready" once the compositor has
configured and mapped it, and "enter", "motion", "leave", "button" with
surface-local coordinates. Like QtWayland (and so Quickshell), it releases
its wl_pointer when the seat loses its pointer and asks for a new one when the
seat gains one again ("seat" lines), so it sees what the shell would. Connects
only to the socket path given on the command line. Stdlib only, like
lib/kuwai_vinput.py.
"""
import argparse
import json
import mmap
import os
import select
import socket
import struct
import sys
import time

ANCHOR_TOP = 1
ANCHOR_LEFT = 4
LAYER_OVERLAY = 3
FORMAT_XRGB8888 = 1


class ProbeError(RuntimeError):
    pass


def _wl_str(text):
    raw = text.encode("utf-8") + b"\x00"
    return struct.pack("<I", len(raw)) + raw + (b"\x00" * ((-len(raw)) & 3))


def _read_str(payload, off):
    (slen,) = struct.unpack_from("<I", payload, off)
    text = payload[off + 4 : off + 4 + max(0, slen - 1)].decode("utf-8", "replace")
    return text, off + 4 + ((slen + 3) & ~3)


def _fixed(raw):
    return raw / 256.0


class Probe:
    def __init__(self, socket_path, out=sys.stdout):
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.connect(str(socket_path))
        self.buf = b""
        self.next_id = 2
        self.globals = {}
        self.handlers = {}
        self.out = out
        self.outputs = {}
        self.configured = None
        self.surface = None
        self.pointer = None
        self.callbacks = set()

    def emit(self, kind, **fields):
        self.out.write(json.dumps({"ev": kind, "t": round(time.monotonic() * 1000), **fields}) + "\n")
        self.out.flush()

    def new_id(self, handler=None):
        oid = self.next_id
        self.next_id += 1
        if handler is not None:
            self.handlers[oid] = handler
        return oid

    def send(self, oid, opcode, payload=b"", fds=None):
        msg = struct.pack("<IHH", oid, opcode, 8 + len(payload)) + payload
        if fds:
            socket.send_fds(self.sock, [msg], fds)
        else:
            self.sock.sendall(msg)

    def bind(self, iface, version, handler=None):
        if iface not in self.globals:
            raise ProbeError(f"compositor does not advertise {iface}")
        name, ver = self.globals[iface][0]
        oid = self.new_id(handler)
        self.send(self.registry, 0, struct.pack("<I", name) + _wl_str(iface) + struct.pack("<II", min(ver, version), oid))
        return oid

    def pump(self, timeout):
        ready, _, _ = select.select([self.sock], [], [], max(0.0, timeout))
        if ready:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise ProbeError("Wayland socket closed")
            self.buf += chunk
        while len(self.buf) >= 8:
            oid, op, size = struct.unpack_from("<IHH", self.buf, 0)
            if size < 8 or len(self.buf) < size:
                break
            payload = self.buf[8:size]
            self.buf = self.buf[size:]
            self.dispatch(oid, op, payload)

    def dispatch(self, oid, op, payload):
        if oid == 1 and op == 0:
            err_oid, code = struct.unpack_from("<II", payload, 0)
            msg, _ = _read_str(payload, 8)
            raise ProbeError(f"wl_display error {err_oid}/{code}: {msg}")
        if oid in self.callbacks and op == 0:
            self.callbacks.discard(oid)
            return
        handler = self.handlers.get(oid)
        if handler is not None:
            handler(op, payload)

    def roundtrip(self, timeout=3.0):
        cb = self.new_id()
        self.callbacks.add(cb)
        self.send(1, 0, struct.pack("<I", cb))
        deadline = time.monotonic() + timeout
        while cb in self.callbacks:
            left = deadline - time.monotonic()
            if left <= 0:
                raise ProbeError("roundtrip timed out")
            self.pump(left)

    def on_registry(self, op, payload):
        if op == 0:
            (name,) = struct.unpack_from("<I", payload, 0)
            iface, off = _read_str(payload, 4)
            (ver,) = struct.unpack_from("<I", payload, off)
            self.globals.setdefault(iface, []).append((name, ver))

    def setup(self):
        self.registry = self.new_id(self.on_registry)
        self.send(1, 1, struct.pack("<I", self.registry))
        self.roundtrip()
        for name, ver in self.globals.get("wl_output", []):
            oid = self.new_id()
            self.outputs[oid] = {"global": name, "name": ""}
            self.handlers[oid] = self._output_handler(oid)
            self.send(self.registry, 0, struct.pack("<I", name) + _wl_str("wl_output") + struct.pack("<II", min(ver, 4), oid))
        self.roundtrip()

    def _output_handler(self, oid):
        def handle(op, payload):
            if op == 4:
                self.outputs[oid]["name"], _ = _read_str(payload, 0)
        return handle

    def on_layer_surface(self, op, payload):
        if op == 0:
            serial, w, h = struct.unpack_from("<III", payload, 0)
            self.send(self.layer_surface, 6, struct.pack("<I", serial))
            self.configured = (w, h)
        elif op == 1:
            raise ProbeError("layer surface closed by the compositor")

    def on_seat(self, op, payload):
        if op != 0:
            return
        (caps,) = struct.unpack_from("<I", payload, 0)
        if caps & 1 and self.pointer is None:
            self.pointer = self.new_id(self.on_pointer)
            self.send(self.seat, 0, struct.pack("<I", self.pointer))
            self.emit("seat", pointer=True)
        elif not caps & 1 and self.pointer is not None:
            self.send(self.pointer, 1)
            self.handlers.pop(self.pointer, None)
            self.pointer = None
            self.emit("seat", pointer=False)

    def on_pointer(self, op, payload):
        if op == 0:
            serial, surf, sx, sy = struct.unpack_from("<IIii", payload, 0)
            self.emit("enter", mine=surf == self.surface, x=_fixed(sx), y=_fixed(sy))
        elif op == 1:
            serial, surf = struct.unpack_from("<II", payload, 0)
            self.emit("leave", mine=surf == self.surface)
        elif op == 2:
            _t, sx, sy = struct.unpack_from("<Iii", payload, 0)
            self.emit("motion", x=_fixed(sx), y=_fixed(sy))
        elif op == 3:
            _serial, _t, button, state = struct.unpack_from("<IIII", payload, 0)
            self.emit("button", button=button, pressed=bool(state))

    def map(self, output_name, x, y, w, h, colour=0x00FF00FF, *, layer=LAYER_OVERLAY, namespace="kuwai-probe", transparent=False):
        compositor = self.bind("wl_compositor", 4)
        shm = self.bind("wl_shm", 1)
        layer_shell = self.bind("zwlr_layer_shell_v1", 4)
        self.seat = self.bind("wl_seat", 5, self.on_seat)
        output = 0
        if output_name:
            for oid, info in self.outputs.items():
                if info["name"] == output_name:
                    output = oid
            if not output:
                raise ProbeError(f"no output named {output_name}")
        self.surface = self.new_id()
        self.send(compositor, 0, struct.pack("<I", self.surface))
        self.layer_surface = self.new_id(self.on_layer_surface)
        self.send(
            layer_shell,
            0,
            struct.pack("<IIII", self.layer_surface, self.surface, output, layer) + _wl_str(namespace),
        )
        self.send(self.layer_surface, 0, struct.pack("<II", w, h))
        self.send(self.layer_surface, 1, struct.pack("<I", ANCHOR_TOP | ANCHOR_LEFT))
        self.send(self.layer_surface, 2, struct.pack("<i", -1))
        self.send(self.layer_surface, 3, struct.pack("<iiii", y, 0, 0, x))
        self.send(self.surface, 6)
        deadline = time.monotonic() + 3.0
        while self.configured is None:
            left = deadline - time.monotonic()
            if left <= 0:
                raise ProbeError("layer surface was never configured")
            self.pump(left)
        stride = w * 4
        size = stride * h
        fd = os.memfd_create("kuwai-probe", os.MFD_CLOEXEC)
        try:
            os.ftruncate(fd, size)
            with mmap.mmap(fd, size) as mem:
                mem.write(struct.pack("<I", colour) * (w * h))
            pool = self.new_id()
            self.send(shm, 0, struct.pack("<Ii", pool, size), fds=[fd])
        finally:
            os.close(fd)
        buffer = self.new_id()
        self.send(pool, 0, struct.pack("<IiiiiI", buffer, 0, w, h, stride, 0 if transparent else FORMAT_XRGB8888))
        self.send(self.surface, 1, struct.pack("<Iii", buffer, 0, 0))
        self.send(self.surface, 9, struct.pack("<iiii", 0, 0, w, h))
        self.send(self.surface, 6)
        self.roundtrip()
        self.emit("ready", output=output_name, x=x, y=y, w=w, h=h, configured=list(self.configured))

    def run(self, seconds):
        deadline = time.monotonic() + seconds
        while True:
            left = deadline - time.monotonic()
            if left <= 0:
                return
            self.pump(min(left, 0.5))


def main(argv=None):
    ap = argparse.ArgumentParser(description="Known-position Wayland surface that reports pointer events.")
    ap.add_argument("--socket", required=True)
    ap.add_argument("--output", default="")
    ap.add_argument("--x", type=int, required=True)
    ap.add_argument("--y", type=int, required=True)
    ap.add_argument("--w", type=int, default=200)
    ap.add_argument("--h", type=int, default=120)
    ap.add_argument("--seconds", type=float, default=10.0)
    args = ap.parse_args(argv)
    try:
        probe = Probe(args.socket)
        probe.setup()
        probe.map(args.output, args.x, args.y, args.w, args.h)
        probe.run(args.seconds)
        return 0
    except (OSError, ProbeError) as exc:
        print(json.dumps({"ev": "error", "message": str(exc)}), flush=True)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
