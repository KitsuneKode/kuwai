import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
RUNNER = Path("/usr/lib/qt6/bin/qmltestrunner")


@pytest.mark.skipif(not RUNNER.is_file(), reason="needs Qt 6 qmltestrunner")
def test_unloading_a_menu_releases_all_three_shadow_materials(tmp_path):
    components = ROOT / "shell/components"
    elevation = (components / "Elevation.qml").read_text().replace("import qs.config", "")
    (tmp_path / "Elevation.qml").write_text(elevation.replace("Theme.", "host."))
    if (components / "SoftShadow.qml").exists():
        shutil.copy2(components / "SoftShadow.qml", tmp_path)
    case = tmp_path / "tst_lifetime.qml"
    case.write_text("""
import QtQuick
import QtTest

Item {
    id: host
    width: 360; height: 240
    property real r4: 22
    function shadow(alpha) { return Qt.rgba(0, 0, 0, alpha); }
    function pixelRatio(item) { return 1; }
    Loader {
        id: menu
        anchors.fill: parent
        active: false
        sourceComponent: Elevation { target: host }
    }
    TestCase {
        name: "ShadowLifetime"
        when: windowShown
        property QtObject contact
        property QtObject middle
        property QtObject ambient
        function test_close() {
            menu.active = true;
            tryCompare(menu, "status", Loader.Ready);
            const layers = menu.item.children;
            compare(layers.length, 3);
            ambient = layers[0].children[0];
            middle = layers[1].children[0];
            contact = layers[2].children[0];
            verify(!!contact && !!middle && !!ambient);
            menu.active = false;
            wait(30);
            gc();
            compare(contact, null);
            compare(middle, null);
            compare(ambient, null);
        }
    }
}
""")
    env = dict(PATH="/usr/bin:/bin", HOME=str(tmp_path), XDG_RUNTIME_DIR=str(tmp_path), QT_QPA_PLATFORM="offscreen")
    result = subprocess.run([RUNNER, "-input", case], env=env, text=True, capture_output=True, timeout=15)
    assert result.returncode == 0, result.stdout + result.stderr
