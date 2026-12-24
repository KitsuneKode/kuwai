"""A steady hand inside the sandbox: glides its pointer and presses, one JSON line at a time on a socket."""
import json
import socket
import sys
import time

sys.path.insert(0, "/run/sbx-lib")
from kuwai_vinput import VirtualPointer

STEP = 1 / 120


def ease(t):
    return t * t * t * (10 - 15 * t + 6 * t * t)


def throw(t):
    return 1 - (1 - t) ** 3


def glide(pointer, order):
    x1, y1, x2, y2 = order["from"] + order["to"]
    span, start = order["ms"] / 1000, time.monotonic()
    curve, bow = {"ease": ease, "throw": throw}[order.get("curve", "ease")], order.get("bow", 0)
    while True:
        t = min(1.0, (time.monotonic() - start) / span)
        k = curve(t)
        lift = bow * 4 * k * (1 - k)
        pointer.move_abs(x1 + (x2 - x1) * k, y1 + (y2 - y1) * k - lift, order["w"], order["h"])
        if t >= 1:
            return
        time.sleep(STEP)


def main():
    server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    server.bind(sys.argv[1])
    server.listen(4)
    with VirtualPointer(sys.argv[2]) as pointer:
        while True:
            peer, _ = server.accept()
            with peer, peer.makefile("rw") as lines:
                for line in lines:
                    order = json.loads(line)
                    if order["do"] == "glide":
                        glide(pointer, order)
                    else:
                        pointer.button("left", order["do"] == "press")
                    lines.write("ok\n")
                    lines.flush()


if __name__ == "__main__":
    main()
