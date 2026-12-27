import json
import os
import socket
import struct


def watch(sock):
    display, registry, manager = 1, 2, 3
    outputs, names, modes = {}, {}, {}
    power = b"zwlr_output_power_manager_v1"
    available = False
    next_id = 4

    def send(obj, opcode, payload=b""):
        sock.sendall(struct.pack("=II", obj, (8 + len(payload)) << 16 | opcode) + payload)

    def bind(key, interface, version, obj):
        name = interface + b"\0"
        send(registry, 0, struct.pack("=II", key, len(name)) + name.ljust((len(name) + 3) & ~3, b"\0")
             + struct.pack("=II", version, obj))

    def publish(output):
        if output in names and output in modes:
            print(json.dumps([names[output], modes[output]]), flush=True)

    send(display, 1, struct.pack("=I", registry))
    with sock.makefile("rb") as stream:
        while header := stream.read(8):
            obj, word = struct.unpack("=II", header)
            opcode, size = word & 65535, word >> 16
            if size < 8 or size % 4:
                return
            data = stream.read(size - 8)
            if len(data) != size - 8:
                return
            if obj == registry and opcode == 0:
                key, length = struct.unpack_from("=II", data)
                interface = data[8:8 + length - 1]
                version, = struct.unpack_from("=I", data, len(data) - 4)
                if interface == power and not available:
                    bind(key, power, 1, manager)
                    available = True
                    for output in outputs.values():
                        send(manager, 0, struct.pack("=II", output + 1, output))
                elif interface == b"wl_output" and version >= 4:
                    output = outputs[key] = next_id
                    next_id += 2
                    bind(key, interface, 4, output)
                    if available:
                        send(manager, 0, struct.pack("=II", output + 1, output))
            elif obj == registry and opcode == 1:
                key, = struct.unpack("=I", data)
                output = outputs.pop(key, None)
                if output:
                    if available:
                        send(output + 1, 1)
                    send(output, 0)
                    names.pop(output, None)
                    modes.pop(output, None)
            elif obj in outputs.values() and opcode == 4:
                names[obj] = data[4:].split(b"\0", 1)[0].decode()
                publish(obj)
            elif obj - 1 in outputs.values() and opcode == 0:
                mode, = struct.unpack("=I", data)
                modes[obj - 1] = bool(mode)
                publish(obj - 1)


if __name__ == "__main__":
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection:
        connection.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ["WAYLAND_DISPLAY"]))
        watch(connection)
