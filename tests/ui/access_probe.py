import subprocess
import time

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi

Atspi.init()
desktop = Atspi.get_desktop(0)


def walk(node):
    yield node
    for i in range(node.get_child_count()):
        child = node.get_child_at_index(i)
        if child:
            yield from walk(child)


def find(name, showing=True):
    for _ in range(400):
        for node in walk(desktop):
            if node.get_name() == name and (not showing or has(node, "VISIBLE")):
                return node
        time.sleep(0.05)
    raise AssertionError(f"Missing accessible control {name}")


def has(node, state):
    return node.get_state_set().contains(getattr(Atspi.StateType, state))


def activate(name, action="Press"):
    node = find(name)
    for i in range(Atspi.Action.get_n_actions(node)):
        if Atspi.Action.get_action_name(node, i) == action:
            Atspi.Action.do_action(node, i)
            time.sleep(0.25)
            return
    raise AssertionError(f"Missing action {action} on {name}")


app = subprocess.Popen(["qs", "-p", "/app/shell/access.qml"])
try:
    activate("Tray test")
    find("Tray activated")
    passwords = [node for node in walk(desktop) if node.get_role() == Atspi.Role.PASSWORD_TEXT]
    assert len(passwords) == 1
    field = passwords[0]
    assert "Check the sample" in field.get_description()
    assert field.get_name() == "Sample password"
    for action in ("Show password", "Hide password"):
        assert "Synthetic-7649" not in Atspi.Text.get_text(field, 0, -1)
        assert all("Synthetic-7649" not in ((node.get_name() or "") + (node.get_description() or "")) for node in walk(desktop))
        activate(action)
    activate("Brightness", "Increase")
    assert Atspi.Value.get_current_value(find("Brightness")) == 55
    activate("Smooth")
    assert not has(find("Smooth"), "SELECTED")
    assert has(find("Adaptive"), "SELECTED")
    activate("Increase contrast", "Toggle")
    assert has(find("Increase contrast"), "CHECKED")
    activate("Hold to clear sample cache")
    assert has(find("Cancel"), "FOCUSED")
    find("Isolated controls")
    activate("Cancel")
    find("Isolated controls")
    activate("Test restart")
    assert has(find("Cancel"), "FOCUSED")
    find("Isolated controls")
    activate("Cancel")
    find("Isolated controls")
    activate("Test restart")
    activate("Restart")
    find("Action fired")
    print("AT-SPI controls and mock confirmation passed")
finally:
    app.terminate()
    app.wait(timeout=4)
