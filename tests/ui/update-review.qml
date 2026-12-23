import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.island

ShellRoot {
    Window {
        id: scene
        width: 800
        height: 440
        visible: true
        TestCase { id: t; name: "UpdateReview"; when: false }
        UpdatesPanel { id: panel; anchors.fill: parent }
        function find(it, name) {
            if (!it.visible) return null;
            if (it.text === name && typeof it.request === "function") return it;
            for (const child of it.children) {
                const match = find(child, name);
                if (match) return match;
            }
            return null;
        }
        function press(label) {
            const button = find(panel, label);
            if (!button) return false;
            button.forceActiveFocus(Qt.TabFocusReason);
            t.keyClick(Qt.Key_Return);
            t.wait(160);
            return true;
        }
        function exercise() {
            scene.requestActivate();
            panel.go("pkgs");
            for (let n = 0; n < 40 && !panel.packages; n++) t.wait(50);
            if (panel.packages?.length !== 1) return "the packages never loaded";
            panel.go("list");
            Updates.result = { ok: true, orphans: ["sample-unused"], failedUnits: ["example.service"] };
            panel.go("run");
            t.wait(350);
            if (!press("Review…") || !press("Remove…")) return "no review or removal action";
            if (activeFocusItem?.Accessible.name !== "Cancel") return "Cancel did not have focus";
            t.keyClick(Qt.Key_Return);
            t.wait(150);
            if (Updates.running || panel.view !== "run" || !press("Remove…")) return "Cancel did not preserve the result";
            t.keyClick(Qt.Key_Tab);
            if (activeFocusItem?.Accessible.name !== "Remove") return "cannot reach confirmation";
            t.keyClick(Qt.Key_Return);
            for (let n = 0; n < 30 && !find(panel, "Review…") && !message(panel); n++) t.wait(50);
            if (Updates.running || !message(panel)) return "missing recheck failure";
            if (!press("Show log") || !panel.showLog || !press("Hide log")) return "log control failed";
            if (!press("Done") || panel.view !== "list") return "could not leave the report";
            return "";
        }
        function message(it) {
            if (!it.visible) return false;
            if (String(it.text || "").includes("Nothing was removed")) return true;
            return Array.from(it.children).some(child => message(child));
        }
        Timer {
            running: true
            interval: 550
            onTriggered: {
                const issue = scene.exercise();
                console.log(issue ? "UI_SMOKE_FAILED: " + issue : "UI_SMOKE_CAPTURED");
                Qt.quit();
            }
        }
    }
}
