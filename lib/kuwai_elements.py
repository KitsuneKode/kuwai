"""Bounded accessibility worker for the private compositor only."""
import hashlib
import json
import os
import socket
import subprocess
import sys
import time


def stamp(*parts):
    return hashlib.blake2s(json.dumps(parts, sort_keys=True).encode(), digest_size=12).hexdigest()


def clients():
    data = subprocess.check_output(["/usr/bin/hyprctl", "-j", "clients"], timeout=1)
    return [w for w in json.loads(data) if w.get("mapped") and not w.get("hidden")][:64]


def identity(w):
    return stamp(w["pid"], w["address"], w.get("stableId"), w["class"])


def listing(title):
    return [{"id": identity(w)[:8], "app": w["class"][:64], "title": w["title"][:120]}
            for w in clients() if title.casefold() in w["title"].casefold()]


def wait_title(title, seconds):
    if not seconds:
        return listing(title)
    with socket.socket(socket.AF_UNIX) as events:
        events.connect(f"/run/k/hypr/{os.environ['HYPRLAND_INSTANCE_SIGNATURE']}/.socket2.sock")
        end = time.monotonic() + seconds
        while not (matches := listing(title)) and time.monotonic() < end:
            events.settimeout(max(.01, end - time.monotonic()))
            try:
                if not events.recv(65536):
                    break
            except TimeoutError:
                return listing(title)
        return matches


def window(want):
    found = [w for w in clients() if want in (w["title"], identity(w)[:8])]
    return found[0] if len(found) == 1 else None


def bounds(node):
    rect = node.get_extents(Atspi.CoordType.WINDOW)
    return [rect.x, rect.y, rect.width, rect.height]


def children(node, limit):
    for i in range(min(limit, node.get_child_count())):
        child = node.get_child_at_index(i)
        if child:
            yield child


def controls(w):
    desktop = Atspi.get_desktop(0)
    roots = [root for app in children(desktop, 64) if app.get_process_id() == w["pid"]
             for root in children(app, 32) if root.get_name() == w["title"]]
    if len(roots) != 1:
        return
    root, = roots
    stack = [root]
    for _ in range(160):
        if not stack:
            break
        node = stack.pop()
        role = node.get_role()
        if role == Atspi.Role.PASSWORD_TEXT:
            continue
        stack.extend(reversed(list(children(node, min(40, 160 - len(stack))))))
        if role not in (Atspi.Role.PUSH_BUTTON, Atspi.Role.CHECK_BOX, Atspi.Role.TEXT, Atspi.Role.ENTRY,
                        Atspi.Role.LABEL, Atspi.Role.TOGGLE_BUTTON, Atspi.Role.LINK, Atspi.Role.HEADING):
            continue
        name = node.get_name()
        state = node.get_state_set()
        if not name or not state.contains(Atspi.StateType.VISIBLE):
            continue
        box = bounds(node)
        key = stamp(identity(w), root.path, node.path, int(role), name)
        row = dict(ref=key[:8], name=name[:120], role=node.get_role_name()[:32])
        if len(name) <= 120 and state.contains(Atspi.StateType.ENABLED) and box[2] > 0 and box[3] > 0:
            if role in (Atspi.Role.CHECK_BOX, Atspi.Role.TOGGLE_BUTTON) and node.get_n_actions():
                row.update(action="check", checked=state.contains(Atspi.StateType.CHECKED))
            elif role in (Atspi.Role.ENTRY, Atspi.Role.TEXT) and state.contains(Atspi.StateType.EDITABLE):
                if node.is_editable_text():
                    row.update(action="fill")
                elif state.contains(Atspi.StateType.FOCUSED) and not Atspi.Text.get_text(node, 0, 1):
                    row.update(action="type")
            elif role == Atspi.Role.PUSH_BUTTON and node.get_n_actions():
                row.update(action="press")
        old = Atspi.Text.get_text(node, 0, 513) if row.get("action") == "fill" else None
        guard = stamp(key, w["at"], w["size"], w["title"], w["workspace"], box, row, old)
        yield row, guard, node


def interrupted(req):
    from kuwai_sandbox_session import input_interrupted
    return input_interrupted(req)


def perform(w, req, row, node):
    op, value = row.get("action"), req.get("value")
    current = window(identity(w)[:8])
    if interrupted(req) or not current or identity(current) != identity(w) or any(current.get(k) != w.get(k) for k in ("title", "at", "size", "workspace")):
        return {"ok": False, "code": "stale_target"}
    if op == "type" and isinstance(value, str) and value.isprintable() and len(value) <= 128:
        focused = json.loads(subprocess.check_output(["/usr/bin/hyprctl", "-j", "activewindow"], timeout=1))
        node.clear_cache()
        if (interrupted(req) or focused.get("address") != w["address"] or not node.get_state_set().contains(Atspi.StateType.FOCUSED)
                or Atspi.Text.get_text(node, 0, 1)):
            return {"ok": False, "code": "stale_target"}
        from kuwai_sandbox_session import type_text
        code, _ = type_text(["/usr/bin/wtype", "-"], value, os.environ, 3, lambda: interrupted(req))
        if code is None:
            return {"ok": False, "code": "person_has_it"}
        sent = code == 0
    elif op == "fill" and isinstance(value, str) and len(value) <= 512:
        sent = node.set_text_contents(value)
    elif op == "check" and type(value) is bool:
        sent = row["checked"] == value or node.do_action(0)
    elif op == "press" and value is None:
        sent = node.do_action(0)
    else:
        return {"ok": False, "code": "bad_action"}
    until = time.monotonic() + 1
    while sent and time.monotonic() < until:
        time.sleep(.04)
        if interrupted(req):
            return {"ok": False, "code": "person_has_it"}
        now = window(identity(w)[:8])
        if op == "press":
            if now is None and not any(identity(a) == identity(w) for a in clients()):
                return {"ok": True, "effect": "closed"}
            continue
        if not now:
            break
        node.clear_cache()
        if op in ("fill", "type") and Atspi.Text.get_text(node, 0, 513) == value:
            return {"ok": True, "effect": "filled"}
        if op == "check" and node.get_state_set().contains(Atspi.StateType.CHECKED) == value:
            return {"ok": True, "effect": "checked", "checked": value}
    return {"ok": False, "code": "unconfirmed"}


def inspect(req):
    if "window" not in req:
        return {"ok": True, "windows": wait_title(req.get("query", ""), req.get("wait", 0))}
    w = window(req["window"])
    if not w:
        return {"ok": False, "code": "ambiguous_or_gone"}
    global Atspi
    import gi
    gi.require_version("Atspi", "2.0")
    from gi.repository import Atspi
    Atspi.init()
    Atspi.set_timeout(350, 800)
    rows = []
    for row, guard, node in controls(w):
        if "guard" in req:
            if guard == req["guard"] and row["ref"] == req["ref"]:
                return perform(w, req, row, node)
        elif req.get("query", "").casefold() in row["name"].casefold():
            rows.append(dict(row, guard=guard))
            if len(rows) == 32:
                break
    if "guard" in req:
        return {"ok": False, "code": "stale_target"}
    return {"ok": True, "window": identity(w)[:8], "title": w["title"][:120], "controls": rows}


if __name__ == "__main__":
    if os.getenv("XDG_RUNTIME_DIR") != "/run/k" or not os.getenv("KUWAI_SANDBOX_SESSION"):
        sys.exit("sandbox only")
    sys.path.insert(0, "/run/sbx-lib")
    print(json.dumps(inspect(json.load(sys.stdin))))
