import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.components
import qs.config
import qs.services
import qs.modules.island
import "services/keyProbe.mjs" as KeyProbe
import "services/keynav.mjs" as Nav

ShellRoot {
    Window {
        id: scene
        visible: true
        width: 1100; height: 720
        color: Theme.glassSolid
        property int escapes: 0
        readonly property var panels: [
            { name: "launcher", comp: launcherC, types: true },
            { name: "settings", comp: settingsC, types: true },
            { name: "theme", comp: themeC },
            { name: "keys", comp: keysC, types: true },
            { name: "commands", comp: commandsC, types: true },
            { name: "switcher", comp: switcherC },
            { name: "calendar", comp: calendarC },
            { name: "power", comp: powerC },
            { name: "system", comp: systemC },
            { name: "updates", comp: updatesC },
            { name: "media", comp: mediaC },
            { name: "cleanup", comp: cleanupC },
            { name: "agents", comp: agentsC },
            { name: "usage", comp: usageC },
            { name: "notifications", comp: centerC },
            { name: "welcome", comp: welcomeC },
            { name: "read", comp: readC },
            { name: "meeting", comp: meetingC }
        ]
        Component { id: launcherC; LauncherPanel {} }
        Component { id: settingsC; SettingsPanel {} }
        Component { id: themeC; ThemePanel {} }
        Component { id: keysC; KeysPanel {} }
        Component { id: commandsC; CommandsPanel {} }
        Component { id: switcherC; SwitcherPanel {} }
        Component { id: calendarC; CalendarPanel {} }
        Component { id: powerC; PowerPanel {} }
        Component { id: systemC; SystemPanel {} }
        Component { id: updatesC; UpdatesPanel {} }
        Component { id: mediaC; MediaPanel {} }
        Component { id: cleanupC; CleanupPanel {} }
        Component { id: agentsC; AgentsPanel {} }
        Component { id: usageC; UsagePanel {} }
        Component { id: centerC; CenterPanel {} }
        Component { id: welcomeC; WelcomePanel {} }
        Component { id: readC; ReadPanel {} }
        Component { id: meetingC; MeetingPanel {} }

        FocusScope {
            id: host
            focus: true
            width: 1000; height: 680
            property PanelKeys keys: PanelKeys { scope: host }
            Keys.onEscapePressed: { scene.escapes++; Island.back(); }
            Keys.onPressed: e => { if (keys.handle(e, scene)) e.accepted = true; }
            Rectangle {
                id: closeStop
                width: 24; height: 24
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: "Close panel"
                FocusRing {}
            }
            Loader { id: loader; y: 30; width: 980; height: 640; focus: true; active: false }
        }
        TestCase { id: t; name: "PanelWalk"; when: false }

        function inside(it) {
            for (let p = it; p; p = p.parent) if (p === loader || p === host) return true;
            return false;
        }
        function label(it) {
            return it ? KeyProbe.typeOf(it) + " \"" + String(it.Accessible.name || "") + "\"" : "nothing";
        }
        function walk(panel) {
            const faults = [];
            scene.escapes = 0;
            Island.open(panel.name, "", "key");
            loader.sourceComponent = panel.comp;
            loader.active = true;
            loader.focus = true;
            host.forceActiveFocus();
            t.wait(450);
            const first = scene.activeFocusItem;
            if (!first || !scene.inside(first)) faults.push("opening left the keyboard outside the panel (" + scene.label(first) + ")");
            else if (!String(first.Accessible.name || "")) faults.push("opening focused something with no name (" + scene.label(first) + ")");
            if (panel.types && !(first && first.cursorPosition !== undefined)) faults.push("opening did not focus its field (" + scene.label(first) + ")");
            const stops = [];
            for (let i = 0; i < 160; i++) {
                t.keyClick(Qt.Key_Tab);
                const it = scene.activeFocusItem;
                if (!it || !scene.inside(it)) { faults.push("Tab left the panel after " + stops.length + " stops"); break; }
                if (stops.length && it === stops[0]) break;
                if (stops.indexOf(it) >= 0) { faults.push("Tab went round without coming back to the first stop (" + scene.label(it) + ")"); break; }
                stops.push(it);
                const f = KeyProbe.focusFacts(it, it.Accessible.name, it.Accessible.role === Accessible.List || it.Accessible.role === Accessible.Table);
                if (it === closeStop) continue;
                if (!f.name) faults.push("a stop has no name: " + scene.label(it));
                if (!f.shown) faults.push("Tab landed on something not shown: " + scene.label(it));
                else if (!f.ring) faults.push("no focus ring on " + scene.label(it));
            }
            if (stops.length > 2) {
                const at = scene.activeFocusItem;
                t.keyClick(Qt.Key_Backtab);
                if (scene.activeFocusItem !== stops[stops.length - 1]) faults.push("Shift+Tab from " + scene.label(at) + " went to " + scene.label(scene.activeFocusItem));
            }
            const path = host.keys.path, all = path.stops(), places = all.map(path.place);
            if (all.length > 1) {
                const got = Nav.reachable(places, 0);
                for (let i = 0; i < all.length; i++) if (!got.has(i)) faults.push("the arrows never reach " + scene.label(all[i]));
            }
            const deep = scene.activeFocusItem;
            for (let i = 0; i < 4 && Island.panel === panel.name; i++) t.keyClick(Qt.Key_Escape);
            if (Island.panel === panel.name) faults.push("Esc never closed it (from " + scene.label(deep) + ")");
            Island.close();
            console.log("PANEL_WALK " + panel.name + " " + stops.length + " stops: " + stops.slice(0, 40).map(s => String(s.Accessible.name || "?")).join(" | "));
            loader.active = false;
            loader.sourceComponent = null;
            t.wait(80);
            return faults.map(x => panel.name + ": " + x);
        }
        Timer {
            interval: 400; running: true
            onTriggered: {
                if (Nav.KEY.Down !== Qt.Key_Down || Nav.KEY.PageDown !== Qt.Key_PageDown || Nav.KEY.Menu !== Qt.Key_Menu || Nav.KEY.F10 !== Qt.Key_F10
                    || Nav.MOD.Shift !== Qt.ShiftModifier || Nav.MOD.Meta !== Qt.MetaModifier || Nav.KEY.Backtab !== Qt.Key_Backtab) {
                    console.log("UI_SMOKE_FAILED: keynav.mjs key codes differ from Qt's");
                    Qt.quit();
                    return;
                }
                const only = Quickshell.env("KUWAI_WALK_ONLY") || "";
                let faults = [];
                for (const p of scene.panels) if (!only || only.split(",").indexOf(p.name) >= 0) faults = faults.concat(scene.walk(p));
                for (const f of faults) console.log("WALK_FAULT " + f);
                if (faults.length) console.log("UI_SMOKE_FAILED: " + faults.length + " keyboard faults");
                console.log("UI_SMOKE_CAPTURED");
                Qt.quit();
            }
        }
    }
}
