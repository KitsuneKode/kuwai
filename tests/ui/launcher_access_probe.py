"""Drives the launcher as Orca would see it: AT-SPI events, names, states and
actions in a private X server and bus. Keys go to that private Xvfb only."""
import subprocess
import sys
import time

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi, GLib

FIELD = "Search apps, windows, actions"
KEYS = {"Down": 0xFF54, "Escape": 0xFF1B, "Menu": 0xFF67, "Tab": 0xFF09, "Return": 0xFF0D}

Atspi.init()
desktop = Atspi.get_desktop(0)
heard = []
since = 0


def note(event):
    try:
        who = event.source.get_name() or ""
    except GLib.Error:
        who = ""
    data = event.any_data if isinstance(event.any_data, str) else ""
    heard.append((event.type, who, data, event.detail1))


listener = Atspi.EventListener.new(note)
for kind in ("object:announcement", "object:state-changed:focused"):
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
    """The control that takes the keys: the innermost of the groups that hold it."""
    held = [node for node in walk(desktop) if has(node, "FOCUSED")]
    return held[-1] if held else None


def wait(what, check, tries=80):
    for _ in range(tries):
        got = check()
        if got:
            return got
        pump(0.05)
    raise AssertionError(f"{what}; on {[(n.get_role_name(), n.get_name()) for n in walk(desktop) if has(n, 'FOCUSED')]}; heard {heard[-12:]}")


def press(node, action="Press"):
    for i in range(Atspi.Action.get_n_actions(node)):
        if Atspi.Action.get_action_name(node, i) == action:
            Atspi.Action.do_action(node, i)
            pump(0.3)
            return
    raise AssertionError(f"Missing action {action} on {node.get_name()}")


def key(name):
    global since
    since = len(heard)
    Atspi.generate_keyboard_event(KEYS[name], None, Atspi.KeySynthType.SYM)
    pump(0.25)


def hold_return(seconds):
    global since
    since = len(heard)
    Atspi.generate_keyboard_event(36, None, Atspi.KeySynthType.PRESS)
    pump(seconds)
    Atspi.generate_keyboard_event(36, None, Atspi.KeySynthType.RELEASE)
    pump(0.25)


def type_into(field, text):
    global since
    since = len(heard)
    try:
        Atspi.EditableText.set_text_contents(field, text)
    except (GLib.Error, TypeError, NotImplementedError):
        Atspi.EditableText.set_text_contents(field, "")
        Atspi.generate_keyboard_event(0, text, Atspi.KeySynthType.STRING)
    pump(0.4)


def said():
    return [h[2] for h in heard[since:] if h[0] == "object:announcement"]


def described(check, what):
    """What the screen reader is told about the chosen row after the last key: announced, once."""
    try:
        wait(what, lambda: any(check(words) for words in said()))
    except AssertionError as fault:
        on = focused()
        raise AssertionError(f"{fault}; told {said()}, the keyboard is on {on and on.get_name()!r}") from None
    return next(words for words in said() if check(words))


def told(text):
    return [h for h in heard if h[0] == "object:announcement" and h[2] == text]


def field_has_focus():
    return wait("the search field never had the keyboard", lambda: has(find(FIELD, "text"), "FOCUSED"))


app = subprocess.Popen(["qs", "-p", "/app/shell/launcher-access.qml"])
try:
    field = find(FIELD, "text", tries=500)
    field_has_focus()
    first = described(lambda d: d.startswith("Browse commands, Type > for actions and settings, 1 of "), "opening never described the first row")
    print("OPEN", first)
    key("Down")
    second = described(lambda d: not d.startswith("Browse commands") and " of " in d, "Down never moved what the field describes")
    print("DOWN", second)

    type_into(field, "Alpha")
    print("TYPED", described(lambda d: d.startswith("Alpha Notes, Text editor, 1 of "), "typing never described the top hit"))

    type_into(field, "! nothing")
    print("EMPTY", described(lambda d: d == "Nothing running matches “nothing”", "an empty list was never spoken"))

    type_into(field, "! staged")
    described(lambda d: d.startswith("Staged server · shop, ") and "port 3000, this computer" in d, "the first row was never described")
    key("Return")
    stop = wait("Enter never opened the row onto Stop", lambda: (lambda n: n if n and n.get_name() == "Hold to stop Staged server · shop" else None)(focused()))
    print("ENTER opened it, on", repr(stop.get_name()))
    key("Down")
    wait("Down never stepped to the port's Open", lambda: focused() and focused().get_name() == "Open port 3000 in the browser")
    key("Escape")
    wait("Esc never went back to the field", lambda: has(find(FIELD, "text"), "FOCUSED"))
    find("Details", "panel")
    key("Escape")
    wait("the second Esc never closed the row", lambda: not [n for n in walk(desktop) if n.get_name() == "Details" and has(n, "SHOWING")])
    assert Atspi.Text.get_text(find(FIELD, "text"), 0, -1) == "! staged", "closing a row must not clear what was typed"
    print("ESC went back one step at a time")

    key("Return")
    wait("the row never opened again", lambda: focused() and focused().get_name() == "Hold to stop Staged server · shop")
    key("Return")
    assert not any("Stopping" in words for words in said()), "a tap on Hold to stop must not stop it"
    hold_return(1.2)
    described(lambda d: "Stopping" in d, "holding Enter on it never stopped it")
    field_has_focus()
    print("STOP took a hold")

    key("Down")
    described(lambda d: d.startswith("Staged editor, "), "Down never reached the editor")
    key("Return")
    wait("the editor never opened", lambda: focused() and focused().get_name() == "Stop Staged editor")
    key("Return")
    wait("stopping an app with a window never asked first", lambda: has(find("Cancel", "button"), "FOCUSED"))
    key("Return")
    wait(f"cancelling left the keyboard on {focused() and focused().get_name()!r}", lambda: has(find(FIELD, "text"), "FOCUSED"))
    described(lambda d: d.startswith("Staged editor, ") and "Stopping" not in d, "Cancel must not stop it")
    print("CANCEL returned to the field and stopped nothing")

    key("Down")
    described(lambda d: d.startswith("Staged daemon, Belongs to the administrator"), "a locked row never says why")
    assert not [n for n in walk(desktop) if n.get_name() == "Stop Staged daemon"], "a locked row must not offer Stop"
    print("LOCKED says why")

    type_into(field, "Alpha")
    described(lambda d: d.startswith("Alpha Notes, "), "the search never came back")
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
