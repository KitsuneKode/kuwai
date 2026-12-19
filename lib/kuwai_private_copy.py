import os
import signal
import socket
import struct
import sys

from kuwai_vinput import _WaylandClient, _wl_msg, _wl_str

HINT = "x-kde-passwordManagerHint"
TEXT = ("text/plain;charset=utf-8", "text/plain", "UTF8_STRING", "TEXT", "STRING")


class PrivateSelection(_WaylandClient):
    def _init_protocol(self):
        self.sock.sendall(_wl_msg(1, 1, struct.pack("<I", 2)))
        self._roundtrip()
        seat = self._bind("wl_seat", 1)
        manager = self._bind("ext_data_control_manager_v1" if "ext_data_control_manager_v1" in self.globals
                             else "zwlr_data_control_manager_v1", 1)
        self.device = self._alloc_id()
        self.source = self._alloc_id()
        self.sock.sendall(_wl_msg(manager, 1, struct.pack("<II", self.device, seat)))
        self.sock.sendall(_wl_msg(manager, 0, struct.pack("<I", self.source)))
        for mime in (HINT, *TEXT):
            self.sock.sendall(_wl_msg(self.source, 0, _wl_str(mime)))

    def serve(self, value):
        self.sock.settimeout(None)
        self.sock.sendall(_wl_msg(self.device, 0, struct.pack("<I", self.source)))
        pending = []
        while True:
            while len(self.buf) >= 8:
                oid, op, size = struct.unpack_from("<IHH", self.buf)
                if size < 8:
                    return 1
                if len(self.buf) < size:
                    break
                payload, self.buf = self.buf[8:size], self.buf[size:]
                if (oid, op) in ((self.source, 1), (self.device, 2)):
                    return 0
                if (oid, op) == (1, 0):
                    return 1
                if (oid, op) == (self.source, 0):
                    mime = payload[4:].split(b"\0", 1)[0].decode("ascii", "replace")
                    with os.fdopen(pending.pop(0), "wb") as out:
                        if mime == HINT:
                            out.write(b"secret")
                        elif mime in TEXT:
                            out.write(value)
            chunk, fds, flags, _ = socket.recv_fds(self.sock, 65536, 64)
            if not chunk or flags & socket.MSG_CTRUNC:
                return 1
            pending.extend(fds)
            self.buf += chunk


def main():
    value = sys.stdin.buffer.read().removesuffix(b"\n")
    if not value:
        return 1
    display = os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ["WAYLAND_DISPLAY"])
    with PrivateSelection(display) as selection:
        signal.signal(signal.SIGALRM, lambda *_: sys.exit(0))
        signal.alarm(30)
        return selection.serve(value)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, KeyError, RuntimeError, IndexError):
        sys.exit(1)
