"""A small D-Bus client for helpers that wait from login to logout.

PyGObject keeps about 10 MB in a process that only sends a few calls and
listens to a few signals. This reads and writes the messages itself.
"""
from __future__ import annotations

import os
import socket
import struct

BUS = "org.freedesktop.DBus"
LARGEST = 128 * 1024 * 1024
CALL, RETURN, ERROR, SIGNAL = 1, 2, 3, 4
NO_REPLY = 1
FIELDS = {1: "path", 2: "interface", 3: "member", 4: "error", 5: "reply_to", 7: "sender", 8: "signature"}

NUMBERS = {"y": ("B", 1), "b": ("I", 4), "n": ("h", 2), "q": ("H", 2), "i": ("i", 4), "u": ("I", 4), "h": ("I", 4), "x": ("q", 8), "t": ("Q", 8), "d": ("d", 8)}
ALIGN = {**{kind: size for kind, (_, size) in NUMBERS.items()}, "(": 8, "{": 8, "v": 1, "g": 1}


def whole(signature: str, at: int) -> int:
    while signature[at] == "a":
        at += 1
    depth = 0
    while True:
        depth += (signature[at] in "({") - (signature[at] in ")}")
        at += 1
        if not depth:
            return at


class Out:
    def __init__(self) -> None:
        self.data = bytearray()

    def pad(self, size: int) -> None:
        self.data += bytes(-len(self.data) % size)

    def u(self, value: int) -> None:
        self.pad(4)
        self.data += struct.pack("<I", value & 0xFFFFFFFF)

    def s(self, text: str) -> None:
        raw = text.encode("utf-8", "replace").replace(b"\0", b"")
        self.u(len(raw))
        self.data += raw + b"\0"

    def g(self, text: str) -> None:
        self.data += bytes([len(text)]) + text.encode() + b"\0"

    def array(self, size: int, items: list) -> None:
        self.u(0)
        mark = len(self.data)
        self.pad(size)
        start = len(self.data)
        for write in items:
            self.pad(size)
            write()
        struct.pack_into("<I", self.data, mark - 4, len(self.data) - start)

    def strings(self, texts: list[str]) -> None:
        self.array(4, [lambda t=t: self.s(t) for t in texts])

    def hints(self, values: dict[str, str]) -> None:
        def entry(key: str, value: str) -> None:
            self.s(key)
            self.g("s")
            self.s(value)
        self.array(8, [lambda k=k, v=v: entry(k, v) for k, v in values.items()])


class In:
    def __init__(self, data: bytes, order: str, at: int = 0) -> None:
        self.data, self.order, self.at = data, order, at

    def pad(self, size: int) -> None:
        self.at += -self.at % size

    def u(self) -> int:
        self.pad(4)
        (value,) = struct.unpack_from(self.order + "I", self.data, self.at)
        self.at += 4
        return value

    def text(self, size: int) -> str:
        raw = self.data[self.at:self.at + size]
        self.at += size + 1
        return raw.decode("utf-8", "replace")

    def s(self) -> str:
        return self.text(self.u())

    def g(self) -> str:
        size = self.data[self.at]
        self.at += 1
        return self.text(size)

    def values(self, signature: str) -> list:
        return [self.s() if kind in "so" else self.u() for kind in signature]

    def any(self, signature: str) -> list:
        out, at = [], 0
        while at < len(signature):
            end = whole(signature, at)
            out.append(self.one(signature[at:end]))
            at = end
        return out

    def one(self, kind: str) -> object:
        first = kind[0]
        if first in "so":
            return self.s()
        if first == "g":
            return self.g()
        if first == "v":
            (value,) = self.any(self.g())
            return value
        if first == "a":
            size = self.u()
            self.pad(ALIGN.get(kind[1], 4))
            end, items = self.at + size, []
            if end > len(self.data):
                raise ValueError("a list longer than its message")
            while self.at < end:
                items.append(self.one(kind[1:]))
            return dict(items) if kind[1] == "{" else items
        if first in "({":
            self.pad(8)
            return self.any(kind[1:-1])
        code, size = NUMBERS[first]
        self.pad(size)
        (value,) = struct.unpack_from(self.order + code, self.data, self.at)
        self.at += size
        return value


def pack(kind: int, serial: int, fields: list[tuple[int, str, object]], body: bytes = b"", flags: int = 0) -> bytes:
    listed = Out()
    for code, sig, value in fields:
        listed.pad(8)
        listed.data.append(code)
        listed.g(sig)
        if sig == "u":
            listed.u(value)
        elif sig == "g":
            listed.g(value)
        else:
            listed.s(value)
    head = Out()
    head.data += struct.pack("<cBBBIII", b"l", kind, flags, 1, len(body), serial, len(listed.data))
    head.data += listed.data
    head.pad(8)
    return bytes(head.data) + body


def size_of(data: bytes) -> int:
    if len(data) < 16:
        return 0
    order = "<" if data[:1] == b"l" else ">"
    body, _serial, fields = struct.unpack_from(order + "III", data, 4)
    whole = 16 + fields + (-fields % 8) + body
    if whole > LARGEST:
        raise ConnectionError("a message larger than D-Bus allows")
    return whole


def unpack(data: bytes) -> dict:
    order = "<" if data[:1] == b"l" else ">"
    body, serial, fields = struct.unpack_from(order + "III", data, 4)
    msg = {"kind": data[1], "flags": data[2], "serial": serial, "signature": "", "sender": "", "path": "", "interface": "", "member": ""}
    r = In(data, order, 16)
    while r.at < 16 + fields:
        r.pad(8)
        code = data[r.at]
        r.at += 1
        sig = r.g()
        value = r.g() if sig == "g" else r.u() if sig == "u" else r.s()
        if code in FIELDS:
            msg[FIELDS[code]] = value
    msg["body"] = In(data[len(data) - body:], order)
    return msg


def plain(text: str) -> bytes:
    first, *rest = text.split("%")
    return first.encode() + b"".join(bytes.fromhex(part[:2]) + part[2:].encode() for part in rest)


def reach(address: str) -> socket.socket:
    problem: Exception = ConnectionError("no session bus")
    for one in address.split(";"):
        transport, _, rest = one.partition(":")
        if transport != "unix":
            continue
        keys = dict(pair.split("=", 1) for pair in rest.split(",") if "=" in pair)
        where = plain(keys["path"]) if "path" in keys else b"\0" + plain(keys["abstract"]) if "abstract" in keys else None
        if where is None:
            continue
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        try:
            s.connect(where)
            return s
        except OSError as e:
            s.close()
            problem = e
    raise problem


class Bus:
    def __init__(self, address: str = "") -> None:
        address = address or os.environ.get("DBUS_SESSION_BUS_ADDRESS") or f"unix:path={os.environ.get('XDG_RUNTIME_DIR') or f'/run/user/{os.getuid()}'}/bus"
        self.sock = reach(address)
        self.serial = 0
        self.held = bytearray()
        self.sock.sendall(b"\0AUTH EXTERNAL " + str(os.getuid()).encode().hex().encode() + b"\r\n")
        while b"\r\n" not in self.held:
            self.more()
        line, _, rest = bytes(self.held).partition(b"\r\n")
        if not line.startswith(b"OK "):
            raise ConnectionError("the bus refused this user")
        self.held = bytearray(rest)
        self.sock.sendall(b"BEGIN\r\n")

    def more(self) -> None:
        got = self.sock.recv(65536)
        if not got:
            raise ConnectionError("the bus closed")
        self.held += got

    def send(self, kind: int, fields: list[tuple[int, str, object]], signature: str = "", body: bytes = b"", flags: int = 0) -> int:
        self.serial += 1
        if signature:
            fields = [*fields, (8, "g", signature)]
        self.sock.sendall(pack(kind, self.serial, fields, body, flags))
        return self.serial

    def call(self, name: str, path: str, interface: str, member: str, signature: str = "", body: bytes = b"", flags: int = 0) -> int:
        return self.send(CALL, [(1, "o", path), (2, "s", interface), (3, "s", member), (6, "s", name)], signature, body, flags)

    def ask(self, member: str, signature: str = "", *values, flags: int = 0) -> int:
        body = Out()
        for kind, value in zip(signature, values):
            body.s(value) if kind == "s" else body.u(value)
        return self.call(BUS, "/org/freedesktop/DBus", BUS, member, signature, bytes(body.data), flags)

    def ready(self) -> dict | None:
        size = size_of(self.held)
        if not size or len(self.held) < size:
            return None
        data = bytes(self.held[:size])
        del self.held[:size]
        return unpack(data)

    def answer(self, serial: int) -> dict:
        while True:
            msg = self.ready()
            if msg is None:
                self.more()
            elif msg.get("reply_to") == serial:
                if msg["kind"] == ERROR:
                    raise ConnectionError("the bus said no")
                return msg
