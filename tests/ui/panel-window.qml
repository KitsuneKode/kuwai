import QtQuick
import QtTest
import Quickshell
import qs.config
import qs.services
import qs.modules.island

ShellRoot {
    id: scene
    IslandBar {}
    TestCase { id: t; name: "PanelWindow"; when: false }
    function exercise() {
        const screen = Quickshell.screens[0].name;
        for (const name of ["settings", "agents"]) {
            const place = Island.places?.[name];
            if (!place || place.item || place.window) return name + " needs an empty host at rest";
            Island.openOn(name, screen, "key");
            t.wait(350);
            const panel = place.item;
            if (!panel || place.window || Island.panel !== name) return name + " default";
            if (name === "settings") {
                panel.searchText = "hover";
                panel.show(1, false);
            } else panel.grouped = true;
            t.wait(300);
            const page = panel.pageId, pick = panel.pick;
            place.detach();
            t.wait(350);
            if (Island.panel || !place.window || place.item !== panel) return name + " detach";
            const first = place.window;
            Island.toggle(name, screen, "key");
            t.wait(150);
            if (Island.panel || place.window !== first || place.item !== panel) return name + " refocus";
            if (name === "agents") {
                Notifs.shareKnown = true; Notifs.dndMute = true;
                if (!panel.hidden || panel.rows.length) return "private rows";
                Notifs.dndMute = false;
            }
            place.dock();
            t.wait(350);
            if (Island.panel !== name || place.window || place.item !== panel) return name + " dock";
            if (name === "settings" && (panel.pageId !== page || panel.pick !== pick || panel.query !== "hover")) return "lost search";
            if (name === "agents" && !panel.grouped) return "lost grouping";
            Island.close();
            t.wait(650);
            if (place.item || place.window) return name + " still loaded";
        }
        return "";
    }
    Timer {
        interval: 450
        running: true
        onTriggered: {
            const why = scene.exercise();
            console.log(why ? "UI_SMOKE_FAILED: " + why : "UI_SMOKE_CAPTURED");
            Qt.quit();
        }
    }
}
