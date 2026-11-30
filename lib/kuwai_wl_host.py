#!/usr/bin/env python3
"""Minimal private Wayland dmabuf host for Hyprland's Aquamarine backend inside bwrap.

Aquamarine 0.16's headless backend returns drmFD() == -1, so Hyprland 0.57 cannot
create a GBM allocator without either DRM master or a Wayland host advertising
zwp_linux_dmabuf_v1. This stdlib-only host runs inside the sandbox namespace,
advertises only the bound non-NVIDIA render node via zwp_linux_dmabuf_v1, and
sits idle on select() once Hyprland disables WAYLAND-1 and creates headless outputs.
"""
import array
import os
import select
import signal
import socket
import struct
import sys

DRM_FORMAT_ARGB8888 = 0x34325241
DRM_FORMAT_XRGB8888 = 0x34325258
DRM_FORMAT_ABGR8888 = 0x34324241
DRM_FORMAT_XBGR8888 = 0x34324258
MOD_LINEAR = 0
MOD_INVALID = 0x00FFFFFFFFFFFFFF

GLOBALS = (
    (1, "wl_compositor", 6),
    (2, "wl_shm", 1),
    (3, "xdg_wm_base", 6),
    (4, "zwp_linux_dmabuf_v1", 4),
    (5, "wl_seat", 7),
)


def wl_str(text):
    raw = text.encode("utf-8") + b"\x00"
    return struct.pack("<I", len(raw)) + raw + (b"\x00" * ((-len(raw)) & 3))


def wl_arr(raw):
    return struct.pack("<I", len(raw)) + raw + (b"\x00" * ((-len(raw)) & 3))


def wl_msg(obj_id, opcode, payload=b""):
    return struct.pack("<IHH", obj_id, opcode, 8 + len(payload)) + payload


def send_msg(conn, data, fds=()):
    if fds:
        cmsg = [(socket.SOL_SOCKET, socket.SCM_RIGHTS, array.array("i", fds))]
        conn.sendmsg([data], cmsg)
    else:
        conn.sendall(data)


def make_format_table():
    entries = (
        (DRM_FORMAT_ARGB8888, MOD_LINEAR),
        (DRM_FORMAT_XRGB8888, MOD_LINEAR),
        (DRM_FORMAT_ABGR8888, MOD_LINEAR),
        (DRM_FORMAT_XBGR8888, MOD_LINEAR),
        (DRM_FORMAT_ARGB8888, MOD_INVALID),
        (DRM_FORMAT_XRGB8888, MOD_INVALID),
    )
    data = b"".join(struct.pack("<IIQ", fmt, 0, mod) for fmt, mod in entries)
    fd = os.memfd_create("kuwai-dmabuf-fmt", 0)
    os.write(fd, data)
    os.lseek(fd, 0, os.SEEK_SET)
    return fd, len(data), len(entries)


def close_ancillary_fds(ancdata):
    for level, ctype, cdata in ancdata:
        if level == socket.SOL_SOCKET and ctype == socket.SCM_RIGHTS:
            fds = array.array("i")
            fds.frombytes(cdata[: len(cdata) - (len(cdata) % fds.itemsize)])
            for fd in fds:
                try:
                    os.close(fd)
                except OSError:
                    pass


def serve_client(conn, dev_bytes, stop_flag):
    objs = {1: "wl_display"}
    buf = b""
    serial = 1
    while not stop_flag[0]:
        readable, _, _ = select.select([conn], [], [], 1.0)
        if not readable:
            continue
        try:
            chunk, ancdata, _, _ = conn.recvmsg(65536, socket.CMSG_SPACE(64 * 4))
        except OSError:
            break
        close_ancillary_fds(ancdata)
        if not chunk:
            break
        buf += chunk
        while len(buf) >= 8:
            obj_id, opcode, size = struct.unpack_from("<IHH", buf, 0)
            if size < 8 or len(buf) < size:
                break
            payload = buf[8:size]
            buf = buf[size:]
            iface = objs.get(obj_id, "")
            if iface == "wl_display":
                if opcode == 0:
                    (cb_id,) = struct.unpack_from("<I", payload, 0)
                    send_msg(
                        conn,
                        wl_msg(cb_id, 0, struct.pack("<I", 0))
                        + wl_msg(1, 1, struct.pack("<I", cb_id)),
                    )
                elif opcode == 1:
                    (reg_id,) = struct.unpack_from("<I", payload, 0)
                    objs[reg_id] = "wl_registry"
                    out = b"".join(
                        wl_msg(
                            reg_id,
                            0,
                            struct.pack("<I", name) + wl_str(giface) + struct.pack("<I", ver),
                        )
                        for name, giface, ver in GLOBALS
                    )
                    send_msg(conn, out)
            elif iface == "wl_registry" and opcode == 0:
                (slen,) = struct.unpack_from("<I", payload, 4)
                iface_name = payload[8 : 8 + slen - 1].decode("utf-8", "replace")
                off = 8 + ((slen + 3) & ~3)
                _, new_id = struct.unpack_from("<II", payload, off)
                objs[new_id] = iface_name
                if iface_name == "wl_seat":
                    send_msg(
                        conn,
                        wl_msg(new_id, 0, struct.pack("<I", 0))
                        + wl_msg(new_id, 1, wl_str("seat0")),
                    )
                elif iface_name == "wl_shm":
                    send_msg(
                        conn,
                        wl_msg(new_id, 0, struct.pack("<I", 0))
                        + wl_msg(new_id, 0, struct.pack("<I", 1)),
                    )
            elif iface == "wl_compositor" and opcode in (0, 1):
                (new_id,) = struct.unpack_from("<I", payload, 0)
                objs[new_id] = "wl_surface" if opcode == 0 else "wl_region"
            elif iface == "wl_surface":
                if opcode == 3:
                    (cb_id,) = struct.unpack_from("<I", payload, 0)
                    send_msg(
                        conn,
                        wl_msg(cb_id, 0, struct.pack("<I", 1))
                        + wl_msg(1, 1, struct.pack("<I", cb_id)),
                    )
                elif opcode == 0:
                    objs.pop(obj_id, None)
            elif iface == "xdg_wm_base":
                if opcode == 2:
                    xsid, _ = struct.unpack_from("<II", payload, 0)
                    objs[xsid] = "xdg_surface"
                elif opcode == 0:
                    objs.pop(obj_id, None)
            elif iface == "xdg_surface":
                if opcode == 1:
                    (tid,) = struct.unpack_from("<I", payload, 0)
                    objs[tid] = "xdg_toplevel"
                    serial += 1
                    send_msg(
                        conn,
                        wl_msg(tid, 0, struct.pack("<ii", 1280, 720) + wl_arr(b""))
                        + wl_msg(obj_id, 0, struct.pack("<I", serial)),
                    )
                elif opcode == 0:
                    objs.pop(obj_id, None)
            elif iface == "zwp_linux_dmabuf_v1":
                if opcode in (2, 3):
                    (fb_id,) = struct.unpack_from("<I", payload, 0)
                    objs[fb_id] = "zwp_linux_dmabuf_feedback_v1"
                    fd, tbl_size, count = make_format_table()
                    try:
                        send_msg(conn, wl_msg(fb_id, 1, struct.pack("<I", tbl_size)), fds=[fd])
                    finally:
                        os.close(fd)
                    idxs = struct.pack(f"<{count}H", *range(count))
                    send_msg(
                        conn,
                        wl_msg(fb_id, 2, wl_arr(dev_bytes))
                        + wl_msg(fb_id, 4, wl_arr(dev_bytes))
                        + wl_msg(fb_id, 5, wl_arr(idxs))
                        + wl_msg(fb_id, 6, struct.pack("<I", 0))
                        + wl_msg(fb_id, 3, b"")
                        + wl_msg(fb_id, 0, b""),
                    )
                elif opcode == 1:
                    (pid,) = struct.unpack_from("<I", payload, 0)
                    objs[pid] = "zwp_linux_buffer_params_v1"
            elif iface == "zwp_linux_buffer_params_v1" and opcode == 3:
                (bid,) = struct.unpack_from("<I", payload, 0)
                objs[bid] = "wl_buffer"
            elif iface == "wl_shm" and opcode == 0:
                (pid,) = struct.unpack_from("<I", payload, 0)
                objs[pid] = "wl_shm_pool"
            elif iface == "wl_shm_pool" and opcode == 0:
                (bid,) = struct.unpack_from("<I", payload, 0)
                objs[bid] = "wl_buffer"


def main(argv=None):
    args = sys.argv[1:] if argv is None else argv
    if len(args) != 2:
        print("usage: kuwai_wl_host.py SOCKET_PATH RENDER_NODE", file=sys.stderr)
        return 64
    sock_path, render_node = args
    dev_bytes = struct.pack("<Q", os.stat(render_node).st_rdev)
    stop_flag = [False]

    def _stop(_sig, _frame):
        stop_flag[0] = True

    signal.signal(signal.SIGTERM, _stop)
    signal.signal(signal.SIGINT, _stop)
    try:
        os.unlink(sock_path)
    except FileNotFoundError:
        pass
    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        srv.bind(sock_path)
        srv.listen(4)
        os.chmod(sock_path, 0o600)
        while not stop_flag[0]:
            readable, _, _ = select.select([srv], [], [], 0.5)
            if not readable:
                continue
            conn, _ = srv.accept()
            try:
                serve_client(conn, dev_bytes, stop_flag)
            finally:
                conn.close()
    finally:
        srv.close()
        try:
            os.unlink(sock_path)
        except OSError:
            pass
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
