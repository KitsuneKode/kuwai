from pathlib import Path
import shutil
import subprocess

import pytest

ROOT = Path(__file__).resolve().parents[2]
RUNNER = shutil.which("qmltestrunner6") or "/usr/lib/qt6/bin/qmltestrunner"


@pytest.mark.skipif(not Path(RUNNER).is_file(), reason="needs Qt 6 qmltestrunner")
def test_tick_subscription_follows_a_live_listener(tmp_path):
    shutil.copyfile(ROOT / "shell/services/TickListener.qml", tmp_path / "TickListener.qml")
    (tmp_path / "qmldir").write_text("singleton Tick 1.0 Tick.qml\nTickListener 1.0 TickListener.qml\n")
    (tmp_path / "Tick.qml").write_text("""
pragma Singleton
import QtQuick
QtObject {
    property bool awake: true
    property var holds: []
    signal second()
    signal fiveSeconds()
    signal minute()
    function hold(name, on) { holds.push((on ? "+" : "-") + name); }
}
""")
    case = tmp_path / "tst_tick.qml"
    case.write_text("""
import QtQuick
import QtTest
import "."

TestCase {
    id: suite
    name: "ClockOwnership"
    property int count: 0
    Component {
        id: factory
        TickListener {
            triggeredOnStart: true
            onTriggered: suite.count++
        }
    }
    function test_changeCadence() {
        const listener = factory.createObject(suite);
        compare(count, 0);
        tryCompare(suite, "count", 1);
        listener.every = "minute";
        Tick.second();
        Tick.fiveSeconds();
        compare(count, 1);
        Tick.minute();
        compare(count, 2);
        listener.running = false;
        listener.every = "fiveSeconds";
        Tick.fiveSeconds();
        compare(count, 2);
        Tick.awake = false;
        listener.running = true;
        verify(!listener.live);
        Tick.awake = true;
        tryCompare(suite, "count", 3);
        Tick.fiveSeconds();
        compare(count, 4);
        listener.destroy();
        tryVerify(() => Tick.holds.length === 6);
        compare(Tick.holds.join(), "+second,-second,+minute,-minute,+fiveSeconds,-fiveSeconds");
    }
}
""")
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "TMPDIR": str(tmp_path),
           "XDG_RUNTIME_DIR": str(tmp_path), "QT_QPA_PLATFORM": "offscreen"}
    result = subprocess.run([RUNNER, "-input", str(case)], env=env, capture_output=True, text=True, timeout=60)
    assert result.returncode == 0, result.stdout + result.stderr
    assert "0 failed" in result.stdout
