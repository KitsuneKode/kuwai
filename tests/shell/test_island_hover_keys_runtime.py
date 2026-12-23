"""Offscreen Qt 6 verification for expanded island keyboard focus and Escape return."""
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
RUNNER = next(
    (p for p in ("/usr/lib/qt6/bin/qmltestrunner", shutil.which("qmltestrunner6") or "") if p and Path(p).is_file()),
    "",
)
pytestmark = pytest.mark.skipif(not RUNNER, reason="needs Qt 6 qmltestrunner")


HARNESS = """
import QtQuick
import QtTest
import "ui/components"

Item {
    id: root
    width: 600; height: 260
    property int escapeClosed: 0
    property int activated: 0
    FocusScope {
        id: hover
        anchors.fill: parent
        property bool peekKeysHere: false
        focus: peekKeysHere
        PanelKeys { id: hoverKeys; scope: hover }
        function focusFirst() {
            const stops = hoverKeys.path.stops();
            if (stops.length) hoverKeys.path.focusOn(stops[0], true);
            else hover.forceActiveFocus(Qt.TabFocusReason);
        }
        Keys.onEscapePressed: e => {
            if (quickShelf.open) {
                quickShelf.open = false;
                quickShelf.forceActiveFocus(Qt.TabFocusReason);
                e.accepted = true;
                return;
            }
            hover.peekKeysHere = false;
            root.escapeClosed++;
            e.accepted = true;
        }
        Keys.onPressed: e => {
            if (hoverKeys.handle(e, hover.Window.window)) { e.accepted = true; return; }
            e.accepted = false;
        }

        Item {
            id: firstBtn
            x: 10; y: 10; width: 80; height: 24
            activeFocusOnTab: visible
            Keys.onReturnPressed: root.activated += 1
        }
        Item {
            id: quickShelf
            x: 110; y: 10; width: 26; height: 26
            property bool open: false
            activeFocusOnTab: visible
        }
        Item {
            id: moreUsage
            x: 200; y: 10; width: 66; height: 40
            activeFocusOnTab: visible
            Keys.onSpacePressed: root.activated += 10
        }
    }

    TestCase {
        name: "IslandHoverKeyboard"
        when: windowShown
        function init() {
            hover.peekKeysHere = false;
            quickShelf.open = false;
            root.escapeClosed = 0;
            root.activated = 0;
        }
        function test_tab_activation_and_escape_return() {
            hover.peekKeysHere = true;
            hover.focusFirst();
            verify(firstBtn.activeFocus);
            keyClick(Qt.Key_Return);
            compare(root.activated, 1);

            keyClick(Qt.Key_Tab);
            verify(quickShelf.activeFocus);
            keyClick(Qt.Key_Tab);
            verify(moreUsage.activeFocus);
            keyClick(Qt.Key_Space);
            compare(root.activated, 11);

            quickShelf.open = true;
            keyClick(Qt.Key_Escape);
            verify(!quickShelf.open);
            verify(hover.peekKeysHere);
            compare(root.escapeClosed, 0);

            keyClick(Qt.Key_Escape);
            verify(!hover.peekKeysHere);
            compare(root.escapeClosed, 1);
        }
    }
}
"""


def test_expanded_island_keyboard_cycle_and_escape(tmp_path):
    qml = tmp_path / "tst_island_hover_keys.qml"
    qml.write_text(HARNESS)
    (tmp_path / "ui/components").mkdir(parents=True)
    (tmp_path / "ui/services").mkdir()
    shutil.copy2(ROOT / "shell/services/keynav.mjs", tmp_path / "ui/services/keynav.mjs")
    shutil.copy2(ROOT / "shell/components/KeyGroup.qml", tmp_path / "ui/components/KeyGroup.qml")
    shutil.copy2(ROOT / "shell/components/KeyPath.qml", tmp_path / "ui/components/KeyPath.qml")
    shutil.copy2(ROOT / "shell/components/PanelKeys.qml", tmp_path / "ui/components/PanelKeys.qml")
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "XDG_RUNTIME_DIR": str(tmp_path), "QT_QPA_PLATFORM": "offscreen"}
    r = subprocess.run([RUNNER, "-input", str(qml)], env=env, capture_output=True, text=True, timeout=60)
    out = r.stdout + r.stderr
    assert r.returncode == 0, out
    assert re.search(r"Totals: \d+ passed, 0 failed", out), out
