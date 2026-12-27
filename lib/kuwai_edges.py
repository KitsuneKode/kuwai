import json
import os
import selectors
import struct
import sys

from kuwai_probe_surface import Probe, ProbeError


class Push:
    def __init__(self, side):
        self.side = side
        self.reset()

    def reset(self):
        self.last = None
        self.distance = 0

    def move(self, now, dx, dy):
        across, along = (dx, dy) if self.side in ("left", "right") else (dy, dx)
        if self.side in ("left", "top"):
            across = -across
        if across <= abs(along):
            self.reset()
            return False
        if self.last is None or not 0 <= now - self.last <= 160000:
            self.distance = 0
        else:
            self.distance += across
        self.last = now
        if self.distance < 12:
            return False
        self.reset()
        return True


class Edge(Probe):
    def __init__(self, path, index, strip):
        super().__init__(path)
        self.index = index
        self.push = Push(strip["side"])
        self.position = None
        self.buttons = set()
        self.setup()
        self.manager = self.bind("zwp_relative_pointer_manager_v1", 1)
        self.map(strip["screen"], strip["left"], strip["top"], strip["width"], strip["height"],
                 0, layer=2, namespace="kuwai.edge", transparent=True)

    def emit(self, kind, **fields):
        if kind == "seat" and fields["pointer"]:
            self.send(self.manager, 1, struct.pack("<II", self.new_id(self.relative), self.pointer))
        if kind == "button":
            if fields["pressed"]:
                self.buttons.add(fields["button"])
            else:
                self.buttons.discard(fields["button"])
        if kind != "motion":
            self.push.reset()
        if kind in ("enter", "motion"):
            self.position = (fields["x"], fields["y"])
        if kind in ("leave", "seat"):
            self.position = None
            self.buttons.clear()

    def relative(self, op, payload):
        if op or not self.position or self.buttons:
            return
        hi, lo, dx, dy = struct.unpack_from("<IIii", payload)
        if self.push.move(hi << 32 | lo, dx / 256, dy / 256):
            print(json.dumps([self.index, *self.position]), flush=True)


def listen(strips):
    display = os.environ["WAYLAND_DISPLAY"]
    path = os.path.join(os.environ["XDG_RUNTIME_DIR"], display)
    with selectors.DefaultSelector() as poll:
        for i, strip in enumerate(strips):
            edge = Edge(path, i, strip)
            poll.register(edge.sock, selectors.EVENT_READ, edge)
        while True:
            for key, _ in poll.select():
                key.data.pump(0)


if __name__ == "__main__":
    try:
        listen(json.loads(sys.argv[1]))
    except (OSError, ProbeError) as error:
        sys.exit(str(error))
