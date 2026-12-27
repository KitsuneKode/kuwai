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
    function pageScroll(it) {
        if (it.contentY !== undefined && it.width > 400 && it.contentHeight > it.height) return it;
        for (const child of it.children) {
            const hit = pageScroll(child);
            if (hit) return hit;
        }
        return null;
    }
    function exercise() {
        const screen = Quickshell.screens[0].name;
        Notifs.shareKnown = true;
        Kittymux.feedPinned = true;
        Kittymux.feed = { version: 1, agents: ["working", "waiting", "done"].map((state, i) => ({
            key: "fixture" + i, agent: "codex", brand: "codex", title: "Example " + i, state
        })) };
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
            } else {
                if (panel.rows.length < 2) return "missing agent rows";
                panel.choose(1);
            }
            t.wait(300);
            const page = panel.pageId, pick = panel.pick, chosen = panel.picked;
            const flick = name === "settings" ? pageScroll(panel) : null;
            if (name === "settings" && (!flick || !pick)) return "missing page or second result";
            if (flick) flick.contentY = 120;
            panel.keyMap.move.clicked();
            t.wait(350);
            if (Island.panel || !place.window || place.item !== panel) return name + " detach";
            const first = place.window;
            Island.toggle(name, screen, "key");
            t.wait(150);
            if (Island.panel || place.window !== first || place.item !== panel) return name + " refocus";
            if (name === "agents") {
                if (!chosen || panel.picked !== chosen || panel.sel !== 1) return "lost agent selection";
                panel.grouped = true;
                Notifs.dndMute = true;
                if (!panel.hidden || panel.rows.length) return "private rows";
                Notifs.dndMute = false;
            }
            panel.keyMap.move.clicked();
            t.wait(350);
            if (Island.panel !== name || place.window || place.item !== panel) return name + " dock";
            if (name === "settings" && (panel.pageId !== page || panel.pick !== pick || panel.query !== "hover")) return "lost search";
            if (flick && Math.abs(flick.contentY - 120) > 1) return "lost scroll " + flick.contentY;
            if (name === "agents" && !panel.grouped) return "lost grouping";
            Island.close();
            t.wait(650);
            if (place.item || place.window || place.preferred) return name + " still loaded or changed default";
            Settings.set(name + "Place", "window");
            if (place.item || place.window) return "opened without asking";
            Island.openOn(name, screen, "key");
            t.wait(200);
            if (!place.item || !place.window || Island.panel) return name + " preference";
            Island.cleared();
            t.wait(150);
            if (place.item || place.window) return name + " left loaded at lock";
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
