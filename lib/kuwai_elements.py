"""Bounded accessibility worker for the private compositor only.

One process reads and changes controls for as long as it is asked: a request is a line of JSON on stdin, and so is the
answer. It ends by itself after a minute without one. Every step of a change is compared with what was approved
before the first is done. What a step did is read back from the app, never assumed.
"""
import hashlib
import json
import os
import select
import socket
import subprocess
import sys
import time

IDLE_S = 60
MAX_NODES = 600
MAX_CHILDREN = 200
READ_S = 2.0
STEP_S = 1.0
BATCH_S = 6.0
QUIET_S = .02
MAX_STEPS = 12
VALUE_CHARS = 80

ROLES = {
    "PUSH_BUTTON": ("button", "press"), "LINK": ("link", "press"), "PAGE_TAB": ("tab", "press"), "LIST_ITEM": ("row", "press"),
    "MENU": ("menu", "press"), "MENU_ITEM": ("menuitem", "press"), "CHECK_MENU_ITEM": ("menucheck", "check"),
    "CHECK_BOX": ("check", "check"), "TOGGLE_BUTTON": ("toggle", "check"), "SWITCH": ("switch", "check"), "RADIO_BUTTON": ("radio", "check"),
    "ENTRY": ("entry", "fill"), "TEXT": ("entry", "fill"), "LABEL": ("text", ""), "HEADING": ("heading", ""),
}
IN_MENU = ("menuitem", "menucheck")
heard = 0


class Stop(Exception):
    """Ends a request with this code."""


def stamp(*parts):
    return hashlib.blake2s(json.dumps(parts, sort_keys=True).encode(), digest_size=12).hexdigest()


def hypr(request):
    with socket.socket(socket.AF_UNIX) as s:
        s.settimeout(1)
        s.connect(f"/run/k/hypr/{os.environ['HYPRLAND_INSTANCE_SIGNATURE']}/.socket.sock")
        s.sendall(b"j/" + request)
        data = b""
        while chunk := s.recv(65536):
            data += chunk
    return json.loads(data)


def clients():
    return [w for w in hypr(b"clients") if w.get("mapped") and not w.get("hidden")][:64]


def identity(w):
    return stamp(w["pid"], w["address"], w.get("stableId"), w["class"])


def listing(title=""):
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


def connect():
    """Listens to the apps from the start: they only speak up once somebody does."""
    global Atspi, GLib, listener
    import gi
    gi.require_version("Atspi", "2.0")
    from gi.repository import Atspi, GLib
    Atspi.init()
    Atspi.set_timeout(350, 800)

    def on_event(_event):
        global heard
        heard += 1
    listener = Atspi.EventListener.new(on_event)
    for kind in ("object:state-changed", "object:text-changed", "object:children-changed", "object:property-change", "window"):
        listener.register(kind)


def pump(seconds):
    """Until the apps have said something and gone quiet, or for this long."""
    context = GLib.MainContext.default()
    end = time.monotonic() + seconds
    seen, quiet = heard, None
    while time.monotonic() < end:
        while context.iteration(False):
            pass
        if heard != seen:
            seen, quiet = heard, time.monotonic() + QUIET_S
        elif quiet and time.monotonic() >= quiet:
            return
        time.sleep(.004)


def bounds(node):
    rect = node.get_extents(Atspi.CoordType.WINDOW)
    return [rect.x, rect.y, rect.width, rect.height]


def children(node, limit):
    for i in range(min(limit, node.get_child_count())):
        child = node.get_child_at_index(i)
        if child:
            yield child


def roots(pid):
    return [root for app in children(Atspi.get_desktop(0), 64) if app.get_process_id() == pid for root in children(app, 32)]


def private(name):
    from kuwai_kuu_atspi import SECRET_LABEL
    return SECRET_LABEL.search(name)


def describe(w, root, node, role, path):
    """What one control says of itself, and a guard over everything the approval rests on."""
    kind, does = ROLES[role]
    name = node.get_name() or node.get_description() or ""
    state = node.get_state_set()
    has = lambda what: state.contains(getattr(Atspi.StateType, what))
    if not name or not (has("VISIBLE") or kind in IN_MENU):
        return None
    if kind in ("menu", *IN_MENU):
        name = " > ".join([*path, name])
    key = stamp(identity(w), root.path, node.path, role, name if does else "")
    row = dict(ref=key[:8], name=name[:120], role=kind)
    if kind in IN_MENU and not has("SHOWING"):
        row["hidden"] = True
    box, old = bounds(node), None
    enabled = has("ENABLED") or has("SENSITIVE")
    if does and not enabled:
        row["disabled"] = True
    if does == "check":
        row["checked"] = has("CHECKED") or has("PRESSED")
    if does == "fill" and (has("EDITABLE") or node.is_editable_text()):
        old = Atspi.Text.get_text(node, 0, 513)
        if old and not private(name):
            row["value"] = old[:VALUE_CHARS]
    if len(name) <= 120 and enabled and (kind in ("menu", *IN_MENU) or box[2] > 0 and box[3] > 0):
        if does in ("press", "check") and node.get_n_actions():
            row["action"] = does
        elif does == "fill" and has("EDITABLE"):
            if node.is_editable_text():
                row["action"] = "fill"
            elif (has("FOCUSED") or has("FOCUSABLE")) and not old:
                row["action"] = "type"
            else:
                row["keys"] = True
    guard = stamp(key, w["at"], w["size"], w["title"], w["workspace"], box, row, old)
    return row, guard, node, old


def controls(w):
    """Every control of a window in reading order, and whether some were left out."""
    Atspi.get_desktop(0).clear_cache()
    found = [root for root in roots(w["pid"]) if root.get_name() == w["title"]]
    if len(found) != 1:
        return [], False
    root, = found
    names = {getattr(Atspi.Role, name): name for name in ROLES if hasattr(Atspi.Role, name)}
    rows, stack, cut, seen = [], [(root, ())], False, 0
    end = time.monotonic() + READ_S
    while stack:
        if seen >= MAX_NODES or time.monotonic() > end:
            return rows, True
        seen += 1
        node, path = stack.pop()
        try:
            role = node.get_role()
            if role == Atspi.Role.PASSWORD_TEXT:
                continue
            below = path
            if role in names:
                got = describe(w, root, node, names[role], path)
                if got:
                    rows.append(got)
                    if names[role] == "MENU":
                        below = (got[0]["name"],)
            cut = cut or node.get_child_count() > MAX_CHILDREN
            stack.extend((child, below) for child in reversed(list(children(node, MAX_CHILDREN))))
        except GLib.Error:
            continue
    return rows, cut


def interrupted(req):
    from kuwai_sandbox_session import input_interrupted
    return input_interrupted(req)


class Look:
    """A window at one moment: its controls, the windows beside it, and whether the app is done opening and closing any."""

    def __init__(self, sid):
        self.w = window(sid)
        self.windows = listing()
        self.rows, self.cut = controls(self.w) if self.w else ([], False)
        self.by_ref = {row["ref"]: (row, guard, node, old) for row, guard, node, old in self.rows}
        self.said = [row for row, *_ in self.rows]

    def same(self, other):
        return self.said == other.said and self.windows == other.windows

    def calm(self, pid):
        mapped = {w["title"] for w in clients() if w["pid"] == pid}
        named = {r.get_name() for r in roots(pid) if r.get_name() and r.get_state_set().contains(Atspi.StateType.SHOWING)}
        return mapped == named


def settle(req, sid, pid, before, met):
    """Looks until what a step should do has happened and two looks agree, or its time is up."""
    end = time.monotonic() + STEP_S
    last, shown = before, False
    while True:
        pump(QUIET_S if shown else .05)
        if interrupted(req):
            raise Stop("person_has_it")
        now = Look(sid)
        late = time.monotonic() > end
        shown = met(now)
        if late or (shown and now.same(last) and now.calm(pid)):
            return now, shown
        last = now


def act_on(req, w, step, row, node):
    op, value = row.get("action"), step.get("value")
    if op == "type" and isinstance(value, str) and value.isprintable() and len(value) <= 128:
        if not node.get_state_set().contains(Atspi.StateType.FOCUSED):
            node.grab_focus()
            pump(.3)
        focused = hypr(b"activewindow")
        if (interrupted(req) or focused.get("address") != w["address"] or not node.get_state_set().contains(Atspi.StateType.FOCUSED)
                or Atspi.Text.get_text(node, 0, 1)):
            raise Stop("stale_target")
        from kuwai_vinput import type_in_jail
        if not type_in_jail(os.environ["WAYLAND_DISPLAY"], value, lambda: interrupted(req), 3):
            raise Stop("person_has_it")
    elif op == "fill" and isinstance(value, str) and len(value) <= 512:
        node.set_text_contents(value)
    elif op == "check" and type(value) is bool:
        if row["checked"] != value:
            node.do_action(0)
    elif op == "press" and value is None:
        node.do_action(0)
    else:
        raise Stop("bad_action")


def change(req):
    """The approved steps in order. Nothing is done unless all of them still are what was approved."""
    steps, sid = req["steps"], req["window"]
    first = now = Look(sid)
    if not now.w or not isinstance(steps, list) or not 1 <= len(steps) <= MAX_STEPS:
        raise Stop("stale_target")
    for step in steps:
        if step["ref"] not in now.by_ref or now.by_ref[step["ref"]][1] != step["guard"]:
            raise Stop("stale_target")
    others = {i: look for i in (identity(c)[:8] for c in clients() if c["pid"] == first.w["pid"]) if i != sid
              for look in [Look(i)]}
    place = [first.w[k] for k in ("at", "size", "workspace")]
    end, touched, done, state = time.monotonic() + BATCH_S, set(), 0, "done"
    for step in steps:
        ref, value = step["ref"], step.get("value")
        if done:
            if [w["id"] for w in now.windows] != [w["id"] for w in first.windows]:
                state = "windows"
                break
            held = now.by_ref.get(ref)
            was = first.by_ref[ref]
            if (not held or held[0].get("action") != was[0]["action"] or [now.w[k] for k in ("at", "size", "workspace")] != place
                    or ref not in touched and (held[3], held[0].get("checked")) != (was[3], was[0].get("checked"))):
                state = "stale"
                break
            if time.monotonic() > end:
                state = "slow"
                break
        if interrupted(req):
            raise Stop("person_has_it")
        row, _, node, _ = now.by_ref[ref]
        before = now
        if row["action"] == "check":
            met = lambda look: ref not in look.by_ref or look.by_ref[ref][0].get("checked") == value
        elif row["action"] == "press":
            met = lambda look: not look.same(before)
        else:
            met = lambda look: ref not in look.by_ref or look.by_ref[ref][3] == value
        try:
            act_on(req, now.w, step, row, node)
        except GLib.Error:
            pass
        touched.add(ref)
        now, sure = settle(req, sid, first.w["pid"], before, met)
        if not sure:
            state = "unsure"
            break
        done += 1
    known = {w["id"] for w in first.windows}
    new = [w for w in now.windows if w["id"] not in known]
    reply = dict(ok=True, state=state, done=done, before=first.said, view=view(now), opened=new)
    if new:
        reply["beside"] = view(Look(new[-1]["id"]))
    reply["others"] = [dict(before=was.said, **view(look)) for i, was in others.items() for look in [Look(i)] if look.w and look.said != was.said]
    return reply


def view(look):
    if not look.w:
        return None
    return dict(window=identity(look.w)[:8], title=look.w["title"][:120], cut=look.cut,
                controls=[dict(row, guard=guard) for row, guard, *_ in look.rows])


def inspect(req):
    if "window" not in req:
        return {"ok": True, "windows": wait_title(req.get("query", ""), req.get("wait", 0))}
    w = window(req["window"])
    if not w:
        return {"ok": False, "code": "ambiguous_or_gone"}
    if "steps" in req:
        return change(req)
    query, end = req.get("query", "").casefold(), time.monotonic() + req.get("wait", 0)
    while True:
        look = Look(identity(w)[:8])
        if not look.w:
            return {"ok": False, "code": "ambiguous_or_gone"}
        if any(query in row["name"].casefold() for row in look.said) or time.monotonic() >= end:
            return dict(ok=True, **view(look))
        pump(min(.25, end - time.monotonic()))


def serve(inp, outp):
    connect()
    while select.select([inp], [], [], IDLE_S)[0]:
        line = inp.readline()
        if not line:
            return
        try:
            reply = inspect(json.loads(line))
        except Stop as stop:
            reply = {"ok": False, "code": str(stop)}
        except (GLib.Error, OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError):
            reply = {"ok": False, "code": "structure_unavailable"}
        outp.write(json.dumps(reply) + "\n")
        outp.flush()


if __name__ == "__main__":
    if os.getenv("XDG_RUNTIME_DIR") != "/run/k" or not os.getenv("KUWAI_SANDBOX_SESSION"):
        sys.exit("sandbox only")
    sys.path.insert(0, "/run/sbx-lib")
    serve(sys.stdin, sys.stdout)
