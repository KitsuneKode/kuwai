"""The island's keyboard fixes against a real Qt Quick, offscreen.

Two things are pinned here. First, the Qt behaviour the fixes stand on: a
hidden item keeps the keyboard (and its keys), forceActiveFocus() on the scope
around it does not take it back, a key a child accepts never reaches the
panel's scope, and Timer.restart() runs a timer whose `running` binding says
stop. Second, IslandBar's own keyUse watcher and dropHiddenFocus(), lifted out
of the file and run in a small panel: once a focused control hides, its keys
go back to the panel. Runs in qmltestrunner with the offscreen platform and an
empty environment, so nothing of the session is touched. Skips without Qt 6.
"""
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
RUNNER = next((p for p in ("/usr/lib/qt6/bin/qmltestrunner", shutil.which("qmltestrunner6") or "") if p and Path(p).is_file()), "")
pytestmark = pytest.mark.skipif(not RUNNER, reason="needs Qt 6 qmltestrunner")


def block(source: str, start: int) -> str:
    depth = 0
    for i in range(source.index("{", start), len(source)):
        if source[i] == "{":
            depth += 1
        elif source[i] == "}":
            depth -= 1
            if depth == 0:
                return source[start:i + 1]
    raise AssertionError("unclosed block")


def island_bar_parts() -> str:
    src = (ROOT / "shell/modules/island/IslandBar.qml").read_text()
    parts = [block(src, src.index("function inPanel(")), block(src, src.index("function dropHiddenFocus("))]
    key_use = re.search(r"Item \{\s*\n\s*id: keyUse\b", src)
    assert key_use, "IslandBar has no keyUse watcher"
    parts.append(block(src, key_use.start()))
    return "\n".join(parts)


SEMANTICS = """
import QtQuick
import QtTest
import "ui/components"

Item {
    id: top
    width: 300; height: 300
    property bool hold: true
    property int fired: 0
    Timer { id: timer; interval: 30; running: !top.hold; onTriggered: top.fired++ }
    FocusScope {
        id: scope
        anchors.fill: parent
        focus: true
        property string log: ""
        Keys.onEscapePressed: log += "scopeEsc;"
        Keys.onPressed: e => { log += "scopePressed;"; e.accepted = false; }
        Item { id: box; TextInput { id: field; width: 80; height: 20 } }
        FocusScope {
            id: child
            width: 10; height: 10
            property bool take: true
            Keys.onPressed: e => { scope.log += "child;"; if (child.take) e.accepted = true; }
        }
    }
    TestCase {
        name: "QtFocusSemantics"
        when: windowShown
        function test_hidden_field_keeps_keys() {
            field.forceActiveFocus();
            box.visible = false;
            wait(5);
            verify(field.activeFocus);
            keyClick(Qt.Key_A);
            compare(field.text, "a");
            scope.forceActiveFocus();
            verify(field.activeFocus, "forceActiveFocus on the scope leaves the hidden field focused");
            field.focus = false;
            verify(scope.activeFocus && !field.activeFocus);
            box.visible = true;
        }
        function test_accepted_keys_never_bubble() {
            child.forceActiveFocus();
            scope.log = "";
            keyClick(Qt.Key_Down);
            compare(scope.log, "child;");
            child.take = false;
            scope.log = "";
            keyClick(Qt.Key_Escape);
            compare(scope.log, "child;scopeEsc;");
            child.take = true;
        }
        function test_restart_overrides_running_binding() {
            verify(!timer.running);
            timer.restart();
            verify(timer.running);
            wait(90);
            verify(top.fired >= 1);
        }
    }
}
"""

HARNESS = """
import QtQuick
import QtTest
import "ui/components"

Item {
    id: top
    width: 300; height: 300
    Item {
        id: win
        anchors.fill: parent
        property bool panelHere: true
        property int touches: 0
        function touchIdle() { touches++; }
        %(parts)s
        FocusScope {
            id: panelScope
            anchors.fill: parent
            focus: true
            property QtObject keys: QtObject { property KeyPath path: KeyPath { scope: panelScope } }
            Item {
                id: panelLoader
                anchors.fill: parent
                focus: true
                FocusScope {
                    id: panel
                    anchors.fill: parent
                    focus: true
                    property int got: 0
                    Keys.onPressed: e => { got++; e.accepted = true; }
                    Item {
                        id: list
                        anchors.fill: parent
                        Item { id: row; width: 10; height: 10; activeFocusOnTab: true; property int got: 0; Keys.onPressed: e => { got++; e.accepted = true; } }
                        TextInput { id: field; y: 20; width: 80; height: 20 }
                    }
                    Item { id: next; y: 60; width: 10; height: 10; visible: false; activeFocusOnTab: true }
                    FocusScope {
                        id: sub
                        visible: false
                        TextInput { id: subField; focus: true; width: 80; height: 20 }
                    }
                }
            }
        }
    }
    TestCase {
        name: "IslandHiddenFocus"
        when: windowShown
        function init() { win.panelHere = true; list.visible = true; sub.visible = false; next.visible = false; field.text = ""; row.got = 0; panel.got = 0; }
        function test_a_hidden_control_hands_the_keys_to_the_next_one_shown() {
            next.visible = true;
            row.forceActiveFocus(Qt.TabFocusReason);
            list.visible = false;
            wait(10);
            verify(next.activeFocus);
        }
        function test_a_hidden_row_gives_its_keys_back() {
            row.forceActiveFocus();
            list.visible = false;
            wait(10);
            verify(!row.activeFocus);
            verify(panel.activeFocus);
            keyClick(Qt.Key_Return);
            compare(row.got, 0);
            compare(panel.got, 1);
        }
        function test_a_hidden_field_stops_taking_text() {
            field.forceActiveFocus();
            list.visible = false;
            wait(10);
            keyClick(Qt.Key_A);
            compare(field.text, "");
        }
        function test_a_hidden_scope_and_its_field_both_let_go() {
            sub.visible = true;
            subField.forceActiveFocus();
            sub.visible = false;
            wait(10);
            verify(!subField.activeFocus && !sub.activeFocus);
            verify(panel.activeFocus);
        }
        function test_a_closing_panel_is_left_alone() {
            row.forceActiveFocus();
            win.panelHere = false;
            list.visible = false;
            wait(10);
            verify(row.activeFocus);
        }
        function test_moving_focus_counts_as_use() {
            const before = win.touches;
            field.forceActiveFocus();
            row.forceActiveFocus();
            verify(win.touches >= before + 2);
        }
    }
}
"""


def run_qml(tmp_path: Path, name: str, body: str) -> str:
    qml = tmp_path / f"tst_{name}.qml"
    qml.write_text(body)
    (tmp_path / "ui/components").mkdir(parents=True)
    (tmp_path / "ui/services").mkdir()
    shutil.copy2(ROOT / "shell/services/keynav.mjs", tmp_path / "ui/services/keynav.mjs")
    shutil.copy2(ROOT / "shell/components/KeyGroup.qml", tmp_path / "ui/components/KeyGroup.qml")
    shutil.copy2(ROOT / "shell/components/KeyPath.qml", tmp_path / "ui/components/KeyPath.qml")
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "XDG_RUNTIME_DIR": str(tmp_path), "QT_QPA_PLATFORM": "offscreen"}
    r = subprocess.run([RUNNER, "-input", str(qml)], env=env, capture_output=True, text=True, timeout=60)
    out = r.stdout + r.stderr
    assert r.returncode == 0, out
    assert re.search(r"Totals: \d+ passed, 0 failed", out), out
    return out


def test_qt_focus_and_timer_semantics_the_fixes_rely_on(tmp_path):
    run_qml(tmp_path, "semantics", SEMANTICS)


def test_island_bar_gives_a_hidden_controls_keyboard_back(tmp_path):
    run_qml(tmp_path, "island", HARNESS % {"parts": island_bar_parts()})


def test_removed_island_cannot_adopt_the_surviving_screens_name(tmp_path):
    source = (ROOT / "shell/modules/island/IslandBar.qml").read_text()
    binding = next(line for line in source.splitlines() if "property string screenName:" in line)
    run_qml(tmp_path, "unplug", """
import QtQuick
import QtTest

Item {
    property var modelData: ({ name: "External" })
    property var screen: modelData || ({ name: "Laptop" })
    %s
    TestCase {
        name: "UnplugIsland"
        when: windowShown
        function test_removal() {
            compare(screenName, "External");
            modelData = null;
            compare(screenName, "");
            modelData = { name: "Dock" };
            compare(screenName, "Dock");
        }
    }
}
""" % binding)


def test_panel_grab_rearms_only_while_still_wanted(tmp_path):
    src = (ROOT / "shell/components/PanelGrab.qml").read_text()
    (tmp_path / "PanelGrab.qml").write_text(src.replace("import Quickshell.Hyprland", "").replace("WindowUnmap.active", "host.unmapping"))
    (tmp_path / "HyprlandFocusGrab.qml").write_text("""
import QtQuick
QtObject {
    property bool active
    property list<QtObject> windows
    signal cleared()
}
""")
    run_qml(tmp_path, "grab", """
import QtQuick
import QtTest
Item {
    id: host
    property bool unmapping: false
    property bool open: true
    PanelGrab { id: panel; windows: [host]; active: host.open; onCleared: host.open = false }
    TestCase {
        name: "UnmapGrab"
        when: windowShown
        function test_unmap_then_click() {
            host.open = true;
            verify(panel.grab.active);
            host.unmapping = true;
            panel.grab.cleared();
            verify(host.open && !panel.grab.active);
            host.unmapping = false;
            verify(panel.grab.active);
            panel.grab.cleared();
            verify(!host.open && !panel.grab.active);
        }
        function test_leave_during_unmap() {
            host.open = true;
            host.unmapping = true;
            panel.grab.cleared();
            host.open = false;
            host.unmapping = false;
            verify(!panel.grab.active);
        }
    }
}
""")


def test_key_opening_does_not_leave_an_unprotected_interval(tmp_path):
    source = (ROOT / "shell/modules/island/IslandBar.qml").read_text()
    assert "armPanel(keyed);" in source
    arms = source[source.index("property bool armed:"):source.index("PanelGrab {")]
    run_qml(tmp_path, "opening", """
import QtQuick
import QtTest
Item {
    id: win
    property bool keyed: true
    property bool received: false
    property bool panelHere: true
    QtObject { id: approval; property bool keyboard: false }
    %s
    TestCase {
        name: "PanelOpening"
        when: windowShown
        function test_arm() {
            win.armPanel(true);
            verify(!win.armed);
            win.received = true;
            verify(win.armed);
            approval.keyboard = true;
            verify(!win.armed);
            approval.keyboard = false;
            verify(!win.armed);
            win.keyed = false;
            win.armPanel(false);
            verify(!win.armed);
            tryCompare(win, "armed", true);
        }
    }
}
""" % arms.replace("ActConfirm.keyboard", "approval.keyboard").replace("keyUse.Window.active", "win.received"))


def test_settings_leaving_cannot_consume_the_next_destination(tmp_path):
    source = (ROOT / "shell/modules/island/SettingsPanel.qml").read_text()
    ready = block(source, source.index("function reopened()"))
    changed = block(source, source.index("function onSettingsPageChanged()"))
    run_qml(tmp_path, "destination", """
import QtQuick
import QtTest
Item {
    id: settings
    property string current: "island"
    QtObject { id: island; property string panel; property string settingsPage }
    function goTo(page) {
        if (!page) return;
        current = page;
        island.settingsPage = "";
    }
    %s
    Connections { target: island; %s }
    TestCase {
        name: "SettingsDestination"
        when: windowShown
        function test_reopen() {
            settings.enabled = false;
            island.settingsPage = "lock";
            compare(island.settingsPage, "lock");
            island.panel = "settings";
            settings.enabled = true;
            settings.reopened();
            compare(settings.current, "lock");
            compare(island.settingsPage, "");
            island.settingsPage = "power";
            compare(settings.current, "power");
        }
    }
}
""" % (ready.replace("Island.", "island."), changed.replace("Island.", "island.")))


def test_dropping_a_resolved_banner_does_not_reenter_its_wait_binding(tmp_path):
    source = (ROOT / "shell/services/Alerts.qml").read_text()
    logic = source[source.index("    onWaitsChanged:"):source.index("    function say(b)")]
    out = run_qml(tmp_path, "resolved", """
import QtQuick
import QtTest
Item {
    id: root
    property bool covered: true
    property var banner: ({ live: true, id: "ended" })
    property var active: []
    readonly property bool waits: covered || (!!banner && banner.hidden === true)
    %s
    TestCase {
        name: "ResolvedBanner"
        when: windowShown
        function test_clear() {
            root.covered = false;
            tryCompare(root, "banner", null);
            root.covered = true;
            root.banner = { live: true, id: "ended" };
            root.covered = false;
            root.banner = { live: false, id: "replacement" };
            wait(10);
            compare(root.banner.id, "replacement");
        }
    }
}
""" % logic)
    assert "Binding loop" not in out
