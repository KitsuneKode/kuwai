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
        function control(it, label) {
            if (!it.visible) return null;
            if (it.Accessible.name === label && it.activeFocusOnTab) return it;
            for (const child of it.children) {
                const match = control(child, label);
                if (match) return match;
            }
            return null;
        }
        function selection() {
            const arch = [{name:"sample", repo:"extra", old:"1", new:"2"}];
            const aur = [{name:"t3-code-bin", repo:"aur", old:"1", new:"2"}];
            const flatpak = [{name:"Example", app:"org.example.App", id:"user:app/org.example.App/x86_64/stable", old:"1", new:"2"}];
            Updates.trusted = ["t3-code-bin"];
            Updates.checkError = "";
            Updates.data = {checkedAt:Date.now()/1000, repo:arch, aur, flatpak, helper:{state:"stale",trust:"mismatch"}};
            t.wait(180);
            if (Updates.chosenCount !== 3 || find(panel, "Update paused")?.enabled !== false) return "mixed update was offered";
            if (!press("Leave out AUR") || Updates.chosenCount !== 2 || !find(panel, "Update 2")?.enabled) return "Arch fallback failed";
            Updates.pacLocked = true;
            t.wait(90);
            if (!press("Flatpak only") || Updates.chosenCount !== 1 || !find(panel,"Update 1")?.enabled) return "Flatpak depends on a package lock";
            const box = control(panel,"Example, included");
            if (!box) return "missing Flatpak checkbox";
            box.forceActiveFocus(Qt.TabFocusReason);
            t.keyClick(Qt.Key_Space);
            if (Updates.chosenCount) return "Space did not clear Flatpak";
            t.keyClick(Qt.Key_Return);
            if (Updates.chosenCount !== 1) return "Enter did not include Flatpak";
            Updates.pacLocked = false;
            Updates.safety.fixtureIds = ["comt3toolst3code"];
            Updates.excluded = ({});
            Updates.data = {checkedAt:Date.now()/1000, repo:[], aur, flatpak:[], helper:{state:"ok",trust:"release"}};
            t.wait(100);
            if (Updates.chosenCount || !find(panel,"Nothing chosen")) return "selected a running host";
            const tick = control(panel,"Include t3-code-bin");
            if (!tick) return "missing AUR checkbox";
            tick.forceActiveFocus(Qt.TabFocusReason);
            t.keyClick(Qt.Key_Space);
            if (Updates.chosenCount !== 1) return "Space did not select the AUR row";
            t.keyClick(Qt.Key_Return);
            if (Updates.chosenCount || panel.view !== "list") return "Enter opened the recipe from its checkbox";
            Updates.safety.fixtureIds = null;
            Updates.includeRepo = true;
            return "";
        }
        function exercise() {
            scene.requestActivate();
            const failure = selection();
            if (failure) return failure;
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
