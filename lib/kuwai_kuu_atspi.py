"""Read-only AT-SPI look at the active window of one process: what Kuu may name and point at.

Run isolated: python -I kuwai_kuu_atspi.py PID WIDTH HEIGHT
Prints {"safe": bool, "items": [{"text", "role", "rect"}]} with rects in window-local logical
coordinates. "safe" is true only when exactly one top-level of PID is active and its focused
element was found and is not a password or other protected field; otherwise items are empty.
Nothing is ever activated, typed, focused or selected, and no protected value is read.
"""
import json
import os
import re
import sys
import threading
import time
import unicodedata

MAX_APPS = 96
MAX_TOPLEVELS = 32
MAX_NODES = 2500
MAX_DEPTH = 48
MAX_CHILDREN = 400
MAX_ITEMS = 120
MAX_TEXT_ITEMS = 48
MAX_LINES = 3
MAX_CHARS = 160
MAX_READ = 600
TERMINAL_TAIL = 400
SOFT_SECONDS = 1.4
HARD_SECONDS = 3.0
CALL_TIMEOUT_MS = 600
STARTUP_TIMEOUT_MS = 1500
SIZE_SLACK = 2
MARGIN_LIMIT = 160
COORD_LIMIT = 1_000_000

ACTIONABLE = {
    "PUSH_BUTTON": "button",
    "TOGGLE_BUTTON": "toggle",
    "CHECK_BOX": "checkbox",
    "RADIO_BUTTON": "radio",
    "MENU_ITEM": "menuitem",
    "CHECK_MENU_ITEM": "menuitem",
    "RADIO_MENU_ITEM": "menuitem",
    "MENU": "menu",
    "LINK": "link",
    "PAGE_TAB": "tab",
    "COMBO_BOX": "combobox",
    "SPIN_BUTTON": "spin",
    "SLIDER": "slider",
    "LIST_ITEM": "listitem",
}
FIELDS = {"ENTRY": "entry", "TEXT": "entry"}
READ_ONLY = {
    "LABEL": "text",
    "STATIC": "text",
    "TEXT": "text",
    "PARAGRAPH": "text",
    "CAPTION": "text",
    "HEADING": "heading",
    "STATUS_BAR": "status",
    "NOTIFICATION": "alert",
    "ALERT": "alert",
}
URGENT_ROLES = {"alert", "status"}

SECRET_LABEL = re.compile(
    r"pass(?:word|code|phrase)|\bpin\b|secret|\botp\b|one[- ]?time|2fa|two[- ]factor|"
    r"verification code|security code|auth(?:entication)? code|\bcvv\b|\bcvc\b|card number|"
    r"api[- ]?key|private key|\btoken\b|recovery (?:code|key)|passwort|contraseña|mot de passe",
    re.I,
)
PASSWORD_LABEL = re.compile(r"^\s*(?:pass(?:word|phrase|code)|pin)\b[\w ]{0,30}$", re.I)
SECRET_ATTR_KEYS = ("text-input-type", "input-type", "type", "html-input-type", "autocomplete")
SECRET_ATTR_VALUE = re.compile(r"password|one-time-code|\bcc-|secret", re.I)
TERMINAL_PROMPT = re.compile(
    r"(?:pass(?:word|phrase|code)|\bpin\b|token|secret|verification code)[^\n]{0,40}:\s*$", re.I
)
URGENT_TEXT = re.compile(
    r"\b(?:error|failed|failure|denied|invalid|incorrect|warning|cannot|can't|couldn't|unable|"
    r"not found|expired|refused|timed out|required)\b",
    re.I,
)


class Unsafe(Exception):
    pass


def unsafe():
    return {"safe": False, "items": []}


def load_atspi():
    import gi

    gi.require_version("Atspi", "2.0")
    from gi.repository import Atspi

    return Atspi


def clean(text, lines=MAX_LINES):
    if not isinstance(text, str):
        return ""
    out = []
    for raw in text.splitlines():
        line = "".join(
            " " if ch == "\t" or unicodedata.category(ch) == "Zs" else ch
            for ch in raw
            if ch == "\t" or unicodedata.category(ch) not in ("Cc", "Cf", "Co", "Cs")
        )
        line = " ".join(line.split())
        if line:
            out.append(line[:MAX_CHARS])
        if len(out) >= lines:
            break
    return "\n".join(out)


class Probe:
    def __init__(self, atspi, pid, width, height, clock=time.monotonic, budget=SOFT_SECONDS):
        self.a = atspi
        self.pid = pid
        self.width = width
        self.height = height
        self.clock = clock
        self.deadline = clock() + budget
        self.nodes = 0
        self.truncated = False
        self.focused = []
        self.items = []
        self.text_items = 0
        self.seen = set()
        self.roles = {}
        for table in (ACTIONABLE, FIELDS, READ_ONLY):
            for name in table:
                value = getattr(atspi.Role, name, None)
                if value is not None:
                    self.roles.setdefault(value, name)
        self.state = {n: getattr(atspi.StateType, n) for n in ("ACTIVE", "FOCUSED", "SHOWING", "EDITABLE", "DEFUNCT")}
        self.password_role = getattr(atspi.Role, "PASSWORD_TEXT", None)
        self.terminal_role = getattr(atspi.Role, "TERMINAL", None)
        self.transform = (0.0, 0.0, 1.0)

    def out_of_time(self):
        return self.clock() > self.deadline

    def states(self, acc):
        ss = acc.get_state_set()
        return {name for name, value in self.state.items() if ss.contains(value)}

    def children(self, acc):
        count = acc.get_child_count()
        if count > MAX_CHILDREN:
            self.truncated = True
            count = MAX_CHILDREN
        for i in range(max(0, count)):
            child = acc.get_child_at_index(i)
            if child is not None:
                yield child

    def toplevel(self):
        desktop = self.a.get_desktop(0)
        apps = 0
        active = []
        for app in self.children(desktop):
            apps += 1
            if apps > MAX_APPS or self.out_of_time():
                raise Unsafe("too many applications")
            try:
                if app.get_process_id() != self.pid:
                    continue
            except Exception:
                continue
            seen = 0
            for win in self.children(app):
                seen += 1
                if seen > MAX_TOPLEVELS:
                    raise Unsafe("too many top-levels")
                st = self.states(win)
                if "ACTIVE" in st and "DEFUNCT" not in st:
                    active.append(win)
        if len(active) != 1:
            raise Unsafe("no single active top-level")
        return active[0]

    def extents(self, acc):
        try:
            comp = acc.get_component_iface()
            if comp is None:
                return None
            r = comp.get_extents(self.a.CoordType.WINDOW)
        except Exception:
            return None
        x, y, w, h = r.x, r.y, r.width, r.height
        if w <= 0 or h <= 0 or abs(x) > COORD_LIMIT or abs(y) > COORD_LIMIT:
            return None
        return (x, y, w, h)

    def frame(self, win):
        r = self.extents(win)
        if r is None:
            return (0.0, 0.0, 1.0)
        x, y, w, h = r
        if abs(w - self.width) <= SIZE_SLACK and abs(h - self.height) <= SIZE_SLACK:
            return (x, y, 1.0)
        dw, dh = w - self.width, h - self.height
        margins = 0 < dw <= MARGIN_LIMIT and 0 < dh <= MARGIN_LIMIT
        if margins and abs(dw - dh) <= 2 * SIZE_SLACK:
            return (x + dw / 2, y + dh / 2, 1.0)
        sx, sy = self.width / w, self.height / h
        if abs(sx - sy) <= 0.02 * max(sx, sy) and abs(sx - 1) > 0.02:
            return (x, y, sx)
        if margins:
            return (x + dw / 2, y + dh / 2, 1.0)
        return None

    def local(self, acc):
        if self.transform is None:
            return None
        r = self.extents(acc)
        if r is None:
            return None
        ox, oy, s = self.transform
        x0, y0 = (r[0] - ox) * s, (r[1] - oy) * s
        x1, y1 = x0 + r[2] * s, y0 + r[3] * s
        x0, y0 = max(0.0, x0), max(0.0, y0)
        x1, y1 = min(float(self.width), x1), min(float(self.height), y1)
        if x1 - x0 < 1 or y1 - y0 < 1:
            return False
        return [round(x0), round(y0), round(x1 - x0), round(y1 - y0)]

    def attrs(self, acc):
        try:
            got = acc.get_attributes() or {}
            return {str(k).lower(): str(v) for k, v in dict(got).items()}
        except Exception:
            return {}

    def label(self, acc):
        try:
            name = clean(acc.get_name() or "", 1)
            if name:
                return name
            return clean(acc.get_description() or "", 1)
        except Exception:
            return ""

    def body(self, acc):
        try:
            return clean(acc.get_name() or "")
        except Exception:
            return ""

    def protected(self, acc, role, states):
        if role is not None and role == self.password_role:
            return True
        attrs = self.attrs(acc)
        for key in SECRET_ATTR_KEYS:
            if SECRET_ATTR_VALUE.search(attrs.get(key, "")):
                return True
        return False

    def secret_focus(self, acc, role, states, guarded):
        if guarded or self.protected(acc, role, states):
            return True
        editable = "EDITABLE" in states or self.roles.get(role) in FIELDS
        if editable:
            try:
                words = " ".join(filter(None, [acc.get_name() or "", acc.get_description() or ""]))
            except Exception:
                return True
            if SECRET_LABEL.search(words):
                return True
        if role is not None and role == self.terminal_role:
            tail = self.read_text(acc, tail=TERMINAL_TAIL)
            if tail is None or TERMINAL_PROMPT.search(tail.rstrip("\n").splitlines()[-1] if tail.strip() else ""):
                return True
        return False

    def read_text(self, acc, tail=0):
        try:
            text = acc.get_text_iface()
            if text is None:
                return None
            count = text.get_character_count()
            if count <= 0:
                return ""
            if tail:
                return text.get_text(max(0, count - tail), count)
            return text.get_text(0, min(count, MAX_READ))
        except Exception:
            return None

    def add(self, text, role, rect, order, urgent):
        key = (text, role, tuple(rect) if rect else None)
        if not text or key in self.seen:
            return
        self.seen.add(key)
        self.items.append((not urgent, order, {"text": text, "role": role, "rect": rect}))

    def visit(self, acc, depth, guarded, inside, urgent):
        if self.nodes >= MAX_NODES or depth > MAX_DEPTH or self.out_of_time():
            self.truncated = True
            return
        self.nodes += 1
        order = self.nodes
        try:
            states = self.states(acc)
            role = acc.get_role()
        except Exception:
            self.truncated = True
            return
        if "DEFUNCT" in states:
            return
        name = self.roles.get(role)
        is_password = self.protected(acc, role, states)
        if "FOCUSED" in states:
            self.focused.append(self.secret_focus(acc, role, states, guarded or is_password))
        if "SHOWING" not in states and depth > 0:
            return
        editable = "EDITABLE" in states
        here = guarded or is_password or editable
        label = ""
        if depth > 0 and not guarded:
            rect = None
            if is_password:
                label = self.label(acc)
                rect = self.local(acc)
                if rect and PASSWORD_LABEL.match(label):
                    self.add(label, "password", rect, order, False)
            elif name in ACTIONABLE or (name in FIELDS and editable):
                label = self.label(acc)
                rect = self.local(acc)
                if label and rect and label != inside:
                    if editable:
                        content = self.read_text(acc)
                        if content is None or (content and (label in content or content.strip() in label)):
                            label = ""
                    if label:
                        self.add(label, ACTIONABLE.get(name) or FIELDS[name], rect, order, urgent)
            elif name in READ_ONLY and not editable and self.text_items < MAX_TEXT_ITEMS:
                rect = self.local(acc)
                if rect is not False:
                    role_name = READ_ONLY[name]
                    body = self.body(acc)
                    if not body and role_name != "alert":
                        body = clean(self.read_text(acc) or "")
                    if body and body != inside:
                        self.text_items += 1
                        hot = urgent or role_name in URGENT_ROLES or bool(URGENT_TEXT.search(body))
                        self.add(body, role_name, rect or None, order, hot)
                        label = body
            if rect is False:
                return
        child_urgent = urgent or READ_ONLY.get(name) == "alert"
        try:
            kids = list(self.children(acc))
        except Exception:
            self.truncated = True
            return
        for child in kids:
            self.visit(child, depth + 1, here, label or inside, child_urgent)

    def collection_focus(self, win):
        try:
            coll = win.get_collection_iface()
            if coll is None:
                return []
            a = self.a
            states = a.StateSet.new([self.state["FOCUSED"]])
            rule = a.MatchRule.new(
                states, a.CollectionMatchType.ALL, None, a.CollectionMatchType.ALL,
                None, a.CollectionMatchType.ALL, None, a.CollectionMatchType.ALL, False,
            )
            found = coll.get_matches(rule, a.CollectionSortOrder.CANONICAL, 4, True) or []
        except Exception:
            return []
        verdicts = []
        for acc in found[:4]:
            try:
                role = acc.get_role()
                states = self.states(acc)
                guarded = False
                parent = acc
                for _ in range(4):
                    parent = parent.get_parent()
                    if parent is None:
                        break
                    pst = self.states(parent)
                    if self.protected(parent, parent.get_role(), pst) or "EDITABLE" in pst:
                        guarded = True
                        break
            except Exception:
                verdicts.append(True)
                continue
            verdicts.append(self.secret_focus(acc, role, states, guarded))
        return verdicts

    def run(self):
        win = self.toplevel()
        self.transform = self.frame(win)
        self.visit(win, 0, False, "", False)
        if self.truncated or not self.focused:
            self.focused.extend(self.collection_focus(win))
        if not self.focused or any(self.focused):
            raise Unsafe("focus unknown or protected")
        if self.out_of_time():
            raise Unsafe("too slow")
        picked = sorted(self.items, key=lambda t: (t[0], t[1]))[:MAX_ITEMS]
        picked.sort(key=lambda t: t[1])
        return {"safe": True, "items": [t[2] for t in picked]}


def inspect(pid, width, height, atspi=None, clock=time.monotonic, budget=SOFT_SECONDS):
    try:
        if atspi is None:
            atspi = load_atspi()
            atspi.set_timeout(CALL_TIMEOUT_MS, STARTUP_TIMEOUT_MS)
            atspi.init()
        return Probe(atspi, pid, width, height, clock, budget).run()
    except Exception:
        return unsafe()


def parse(argv):
    if len(argv) != 3:
        raise ValueError("usage")
    pid = int(argv[0])
    width, height = float(argv[1]), float(argv[2])
    if pid <= 1 or not (0 < width <= 32768 and 0 < height <= 32768):
        raise ValueError("range")
    return pid, width, height


def main(argv=None, stdout=None, exit=os._exit):
    stdout = stdout or sys.stdout
    lock = threading.Lock()
    done = []

    def emit(result, code):
        with lock:
            if done:
                return
            done.append(code)
            stdout.write(json.dumps(result, ensure_ascii=False, separators=(",", ":")) + "\n")
            stdout.flush()

    def expire():
        emit(unsafe(), 0)
        exit(0)

    try:
        pid, width, height = parse(sys.argv[1:] if argv is None else argv)
    except (ValueError, OverflowError):
        emit(unsafe(), 2)
        return 2
    timer = threading.Timer(HARD_SECONDS, expire)
    timer.daemon = True
    timer.start()
    try:
        emit(inspect(pid, width, height), 0)
    finally:
        timer.cancel()
    return 0


if __name__ == "__main__":
    sys.exit(main())
