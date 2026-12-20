"""Drives the launcher as Orca would see it: AT-SPI events, names, states and
actions in a private X server and bus. Keys go to that private Xvfb only."""
import subprocess
import sys
import time

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi, GLib

FIELD = "Search apps, windows, actions"
KEYS = {"Down": 0xFF54, "Escape": 0xFF1B, "Menu": 0xFF67, "Tab": 0xFF09}

Atspi.init()
desktop = Atspi.get_desktop(0)
heard = []


def note(event):
    try:
        who = event.source.get_name() or ""
    except GLib.Error:
        who = ""
    data = event.any_data if isinstance(event.any_data, str) else ""
    heard.append((event.type, who, data, event.detail1))


listener = Atspi.EventListener.new(note)
for kind in ("object:property-change:accessible-description", "object:announcement", "object:state-changed:focused"):
    listener.register(kind)


def pump(seconds):
    end = time.monotonic() + seconds
    ctx = GLib.MainContext.default()
    while time.monotonic() < end:
        while ctx.iteration(False):
            pass
        time.sleep(0.02)


def walk(node):
    yield node
    for i in range(node.get_child_count()):
        child = node.get_child_at_index(i)
        if child:
            yield from walk(child)


def has(node, state):
    return node.get_state_set().contains(getattr(Atspi.StateType, state))


def find(name, role=None, tries=80):
    for _ in range(tries):
        for node in walk(desktop):
            if node.get_name() == name and has(node, "SHOWING") and (role is None or node.get_role_name() == role):
                return node
        pump(0.05)
    tree = [f"{n.get_role_name()}:{n.get_name()!r}{'' if has(n, 'SHOWING') else ' (hidden)'}" for n in walk(desktop)]
    raise AssertionError(f"Missing accessible {name!r} in {tree[:80]}")


def focused():
    for node in walk(desktop):
        if has(node, "FOCUSED"):
            return node
    return None


def wait(what, check, tries=80):
    for _ in range(tries):
        got = check()
        if got:
            return got
        pump(0.05)
    raise AssertionError(f"{what}; heard {heard[-12:]}")


def press(node, action="Press"):
    for i in range(Atspi.Action.get_n_actions(node)):
        if Atspi.Action.get_action_name(node, i) == action:
            Atspi.Action.do_action(node, i)
            pump(0.3)
            return
    raise AssertionError(f"Missing action {action} on {node.get_name()}")


def key(name):
    Atspi.generate_keyboard_event(KEYS[name], None, Atspi.KeySynthType.SYM)
    pump(0.25)


def type_into(field, text):
    try:
        Atspi.EditableText.set_text_contents(field, text)
    except (GLib.Error, TypeError, NotImplementedError):
        Atspi.EditableText.set_text_contents(field, "")
        Atspi.generate_keyboard_event(0, text, Atspi.KeySynthType.STRING)
    pump(0.4)


def described(field, check, what):
    wait(what + f" (field says {field.get_description()!r})", lambda: check(field.get_description()))
    return field.get_description()


def told(text):
    return [h for h in heard if h[0] == "object:announcement" and h[2] == text]


def field_has_focus():
    return wait("the search field never had the keyboard", lambda: has(find(FIELD, "text"), "FOCUSED"))


app = subprocess.Popen(["qs", "-p", "/app/shell/launcher-access.qml"])
try:
    field = find(FIELD, "text")
    field_has_focus()
    first = described(field, lambda d: d.startswith("Browse commands, Type > for actions and settings, 1 of "), "opening never described the first row")
    print("OPEN", first)
    key("Down")
    second = described(field, lambda d: not d.startswith("Browse commands") and " of " in d, "Down never moved what the field describes")
    assert any(h[0].endswith("accessible-description") and h[1] == FIELD for h in heard), f"no description event; heard {heard}"
    print("DOWN", second)

    type_into(field, "Alpha")
    print("TYPED", described(field, lambda d: d.startswith("Alpha Notes, Text editor, 1 of "), "typing never described the top hit"))

    type_into(field, "! nothing")
    print("EMPTY", described(field, lambda d: d == "Nothing running matches “nothing”", "an empty list was never spoken"))

    type_into(field, "! staged")
    held = described(field, lambda d: d.startswith("Staged editor, ") and d.endswith("hold Enter to end, 1 of 2"), "a held row never said how it commits")
    print("HELD", held)
    find("Results", "list")

    press(find("Hold to end", "button"))
    wait("the hold's confirmation never took the keyboard", lambda: has(find("Cancel", "button"), "FOCUSED"))
    press(find("Cancel", "button"))
    wait(f"cancelling the confirmation left the keyboard on {focused() and focused().get_name()!r}", lambda: has(find(FIELD, "text"), "FOCUSED"))
    print("CANCEL returned to the field")

    daemon = find("Staged daemon", "list item")
    press(daemon)
    wait("a locked process never announced why", lambda: told("Staged daemon · it isn't yours"))
    press(daemon)
    wait("pressing it again never announced it again", lambda: len(told("Staged daemon · it isn't yours")) >= 2)
    print("LOCKED announced twice")

    key("Menu")
    wait("the Menu key never moved the keyboard into the menu", lambda: not has(find(FIELD, "text"), "FOCUSED"))
    def current_item():
        n = focused()
        return n if n and n.get_role_name() == "menu item" and n.get_name() else None

    inside = wait("the menu has no named focused action", current_item)
    print("MENU focus on", inside.get_role_name(), repr(inside.get_name()))
    first_name = inside.get_name()
    key("Down")
    wait("arrow keys never moved focus to the next action",
         lambda: current_item() and current_item().get_name() != first_name)
    key("Escape")
    wait("Esc never gave the keyboard back to the field", lambda: has(find(FIELD, "text"), "FOCUSED"))
    print("MENU closed back to the field")

    type_into(field, ":")
    key("Tab")
    wait("switching the picker's tab was never announced", lambda: told("Symbols"))
    print("TAB announced Symbols")
    print("LAUNCHER_ACCESS_OK")
except AssertionError as fault:
    print("LAUNCHER_ACCESS_FAULT", fault)
    sys.exit(1)
finally:
    app.terminate()
    app.wait(timeout=4)
