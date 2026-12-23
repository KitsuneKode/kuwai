"""Which processes have a window open, and which one was in use last, asked of Hyprland's own socket."""
import json
import os
import socket


def path():
    run, sig = os.environ.get("XDG_RUNTIME_DIR"), os.environ.get("HYPRLAND_INSTANCE_SIGNATURE")
    return os.path.join(run, "hypr", sig, ".socket.sock") if run and sig else ""


def ask(where=None, timeout=0.5):
    """{pid: {"count", "current"}}, or None when the compositor didn't say: not knowing isn't "no windows"."""
    where = where if where is not None else path()
    if not where:
        return None
    try:
        with socket.socket(socket.AF_UNIX) as s:
            s.settimeout(timeout)
            s.connect(where)
            s.sendall(b"j/clients")
            parts = []
            while True:
                chunk = s.recv(65536)
                if not chunk:
                    break
                parts.append(chunk)
        clients = json.loads(b"".join(parts))
    except (OSError, ValueError):
        return None
    out = {}
    for c in clients if isinstance(clients, list) else []:
        pid = c.get("pid")
        if not isinstance(pid, int) or pid <= 0:
            continue
        w = out.setdefault(pid, {"count": 0, "current": False})
        w["count"] += 1
        w["current"] = w["current"] or c.get("focusHistoryID") == 0
    return out
