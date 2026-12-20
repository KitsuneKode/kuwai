import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.island

ShellRoot {
    Window {
        id: scene
        width: 760
        height: 520
        visible: true
        TestCase { id: t; name: "SleepChoice"; when: false }
        PowerPanel { id: power; anchors.fill: parent }
        function prompt() {
            power.current = 1;
            power.run(1);
            for (let i = 0; i < 80 && activeFocusItem?.Accessible.name !== "Cancel"; i++) t.wait(35);
            return activeFocusItem?.Accessible.name === "Cancel" && power.agentTicket === "42";
        }
        function exercise() {
            scene.requestActivate();
            Island.open("power", "", "key");
            t.wait(300);
            if (!prompt()) return "Cancel was not focused";
            t.keyClick(Qt.Key_Return);
            t.wait(240);
            if (power.agentTicket || Goodbye.kind || Island.panel !== "power") return "Cancel changed power state";
            if (!prompt()) return "could not reopen sleep choice";
            t.keyClick(Qt.Key_Tab);
            if (activeFocusItem?.Accessible.name !== "Sleep anyway") return "no explicit override";
            t.keyClick(Qt.Key_Return);
            t.wait(100);
            if (Goodbye.kind !== "suspend" || Goodbye.cmd.slice(-3).join(" ") !== "sleep --pause-agents 42")
                return "confirmed action lost the scoped request";
            return "";
        }
        Timer {
            running: true
            interval: 500
            onTriggered: {
                const issue = scene.exercise();
                console.log(issue ? "UI_SMOKE_FAILED: " + issue : "UI_SMOKE_CAPTURED");
                Qt.quit();
            }
        }
    }
}
