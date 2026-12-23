"""Film one sandbox output in real time: every frame the compositor draws, with the time it was drawn."""
import array
import json
import mmap
import os
import queue
import select
import socket
import struct
import subprocess
import sys
import threading
import time
from pathlib import Path

sys.path[:0] = ["/run/sbx-lib", str(Path(__file__).resolve().parents[2] / "lib")]
from kuwai_vinput import VirtualPointerError, _wl_msg, _WaylandClient

MANAGER = "ext_image_copy_capture_manager_v1"
SOURCES = "ext_output_image_capture_source_manager_v1"
PAINT_CURSORS = 1
XRGB8888 = 1
SLOTS = 14


class Film(_WaylandClient):
    """Copies an output on damage and hands each frame to ffmpeg at a constant rate."""

    def _init_protocol(self):
        self.sock.sendall(_wl_msg(1, 1, struct.pack("<I", 2)))
        self._roundtrip()
        for iface in (MANAGER, SOURCES, "wl_shm", "wl_output"):
            if iface not in self.globals:
                raise VirtualPointerError(f"compositor does not advertise {iface}")
        manager, sources = self._bind(MANAGER, 1), self._bind(SOURCES, 1)
        self.shm = self._bind("wl_shm", 1)
        output = self._bind("wl_output", 1)
        source, self.session = self._alloc_id(), self._alloc_id()
        self.sock.sendall(_wl_msg(sources, 0, struct.pack("<II", source, output))
                          + _wl_msg(manager, 0, struct.pack("<III", self.session, source, PAINT_CURSORS)))

    def events(self, wait):
        ready, _, _ = select.select([self.sock], [], [], wait)
        if ready:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise VirtualPointerError("the sandbox closed its socket")
            self.buf += chunk
        while len(self.buf) >= 8:
            oid, op, size = struct.unpack_from("<IHH", self.buf, 0)
            if size < 8 or len(self.buf) < size:
                break
            payload, self.buf = self.buf[8:size], self.buf[size:]
            if oid == 1 and op == 0:
                raise VirtualPointerError(f"wl_display error: {payload[12:]!r}")
            yield oid, op, payload

    def make_buffers(self, width, height, stride, fmt):
        self.width, self.height = width, height
        self.frame_bytes = stride * height
        total = self.frame_bytes * SLOTS
        fd = os.memfd_create("kuwai-film")
        os.ftruncate(fd, total)
        self.memory = mmap.mmap(fd, total)
        pool = self._alloc_id()
        self.sock.sendmsg(
            [_wl_msg(self.shm, 0, struct.pack("<Ii", pool, total))],
            [(socket.SOL_SOCKET, socket.SCM_RIGHTS, array.array("i", [fd]))],
        )
        os.close(fd)
        self.slots = []
        for i in range(SLOTS):
            buf = self._alloc_id()
            self.sock.sendall(_wl_msg(pool, 0, struct.pack("<IiiiiI", buf, i * self.frame_bytes, width, height, stride, fmt)))
            self.slots.append(buf)

    def ask(self, slot):
        frame = self._alloc_id()
        self.sock.sendall(_wl_msg(self.session, 0, struct.pack("<I", frame))
                          + _wl_msg(frame, 1, struct.pack("<I", self.slots[slot]))
                          + _wl_msg(frame, 2, struct.pack("<iiii", 0, 0, self.width, self.height))
                          + _wl_msg(frame, 3))
        return frame


class Take:
    """A running recording. `mark()` gives the film's own clock, so a script can cut on it."""

    def __init__(self, socket_path, out, fps=60):
        self.film = Film(socket_path, timeout=5.0)
        self.out, self.fps = out, fps
        self.stamps, self.error = [], None
        self.stop_at = None
        self.free = queue.Queue()
        self.ready = queue.Queue()
        self.running = threading.Event()
        self.start = None
        self.thread = threading.Thread(target=self._guard, daemon=True)
        self.thread.start()
        if not self.running.wait(5):
            raise RuntimeError(f"the camera never got a frame: {self.error}")

    def mark(self):
        return time.monotonic() - self.start

    def _guard(self):
        try:
            self._run()
        except Exception as exc:
            self.error = exc

    def _encoder(self, width, height):
        return subprocess.Popen(
            ["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgr0", "-s", f"{width}x{height}", "-r", str(self.fps),
             "-i", "-", "-c:v", "libx264", "-preset", "ultrafast", "-qp", "4", "-pix_fmt", "yuv444p",
             "-color_range", "pc", str(self.out)],
            stdin=subprocess.PIPE)

    def _write(self, encoder):
        """Each drawn frame once; `develop` holds it for as long as the screen did."""
        view = memoryview(self.film.memory)
        size = self.film.frame_bytes
        while (slot := self.ready.get()) is not None:
            encoder.stdin.write(view[slot * size:(slot + 1) * size])
            self.free.put(slot)
        encoder.stdin.close()
        encoder.wait()

    def _run(self):
        film = self.film
        frame, slot, writer, size, formats = None, None, None, None, set()
        while self.stop_at is None:
            for oid, op, data in film.events(0.05):
                if oid == film.session and op == 0:
                    size = struct.unpack("<II", data)
                elif oid == film.session and op == 1:
                    formats.add(struct.unpack("<I", data)[0])
                elif oid == film.session and op == 4 and writer is None:
                    if XRGB8888 not in formats:
                        raise RuntimeError(f"no plain pixels on offer: {formats}")
                    film.make_buffers(size[0], size[1], size[0] * 4, XRGB8888)
                    for i in range(1, SLOTS):
                        self.free.put(i)
                    writer = threading.Thread(target=self._write, args=(self._encoder(*size),))
                    writer.start()
                    slot = 0
                    frame = film.ask(slot)
                elif oid == film.session and op == 5:
                    raise RuntimeError("the compositor ended the recording")
                elif oid == frame and op == 2:
                    hi, lo, ns = struct.unpack("<III", data)
                    drawn = ((hi << 32) | lo) + ns / 1e9
                elif oid == frame and op == 3:
                    if self.start is None:
                        self.start = drawn
                    self.stamps.append(drawn - self.start)
                    self.ready.put(slot)
                    self.running.set()
                    film.sock.sendall(_wl_msg(frame, 0))
                    slot = self.free.get(timeout=20)
                    frame = film.ask(slot)
                elif oid == frame and op == 4:
                    raise RuntimeError(f"the compositor refused a frame ({struct.unpack('<I', data)[0]})")
        self.ready.put(None)
        writer.join()

    def stop(self):
        self.stop_at = self.mark()
        self.thread.join(30)
        self.film.close()
        if self.error:
            raise self.error
        return {"seconds": round(self.stop_at, 3), "drawn": len(self.stamps), "size": [self.film.width, self.film.height],
                "stamps": [round(s, 4) for s in self.stamps]}


def develop(raw, report, out, fps=60):
    """Hold every frame until the next one was drawn, so a slow moment stays slow."""
    (w, h), stamps = report["size"], report["stamps"]
    size = w * h * 3
    reader = subprocess.Popen(["ffmpeg", "-v", "error", "-i", str(raw), "-f", "rawvideo", "-pix_fmt", "bgr24", "-"], stdout=subprocess.PIPE)
    writer = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgr24", "-s", f"{w}x{h}", "-r", str(fps), "-i", "-",
                               "-c:v", "libx264", "-preset", "ultrafast", "-qp", "4", "-pix_fmt", "yuv444p", str(out)], stdin=subprocess.PIPE)
    n = 0
    for until in stamps[1:] + [report["seconds"]]:
        frame = reader.stdout.read(size)
        while n / fps < until:
            writer.stdin.write(frame)
            n += 1
    writer.stdin.close()
    if writer.wait() or reader.wait():
        raise RuntimeError("the film did not develop")


def main():
    out, control = Path(sys.argv[1]), Path(sys.argv[2])
    take = Take(sys.argv[3], out)
    control.with_suffix(".started").write_text(json.dumps({"monotonic": take.start}))
    while not control.exists() and take.error is None:
        time.sleep(0.01)
    report = control.with_suffix(".done.tmp")
    try:
        report.write_text(json.dumps(take.stop()))
    except Exception as exc:
        report.write_text(json.dumps({"error": repr(exc)}))
    report.rename(control.with_suffix(".done"))


if __name__ == "__main__":
    main()
