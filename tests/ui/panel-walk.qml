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
            { name: "system-running", id: "system", comp: runningC, check: scene.checkRunning },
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
        Component {
            id: runningC
            SystemPanel {
                tab: "activity"
                Component.onCompleted: Running.show({ cpus: 16, ram: 16e9, units: [
                    { key: "a", kind: "unit", section: "app", label: "Editor", mem: 9e7, cpu: 0, guard: "ask", why: "windows", windows: 1, pid: 999901, start: 1, children: [] },
                    { key: "b", kind: "job", section: "server", label: "Vite", project: "shop", mem: 8e7, cpu: 0, pid: 999902, start: 1, children: [{ pid: 999902, start: 1, comm: "node", cpu: 0, mem: 8e7 }],
                      ports: [{ port: 5173, host: "127.0.0.1", reach: "here" }] }] })
            }
        }
        function checkRunning(faults) {
            const on = () => String(scene.activeFocusItem ? scene.activeFocusItem.Accessible.name : ""), keys = (...ks) => { for (const k of ks) { t.keyClick(k); t.wait(60); } };
            const want = (ok, what) => { if (!ok) faults.push(what + " (on \"" + on() + "\")"); };
            const busy = () => Object.keys(Running.jobs).length;
            const list = host.keys.path.stops().find(s => /^What's running, /.test(s.Accessible.name));
            if (!list) { faults.push("no list to walk"); return; }
            host.keys.path.focusOn(list, true);
            keys(Qt.Key_Home, Qt.Key_Up);
            want(/^Sort by/.test(on()), "\u2191 from the first row never left the list for the columns");
            const was = JSON.stringify(Running.sort);
            keys(Qt.Key_Return);
            want(JSON.stringify(Running.sort) !== was, "Enter on a column never sorted by it");
            Running.pickSort("");
            host.keys.path.focusOn(list, true);
            keys(Qt.Key_Home, Qt.Key_Backspace);
            want(on() === "Stop Editor", "\u232B never went to the row's Stop");
            keys(Qt.Key_Return);
            t.wait(300);
            want(on() === "Cancel" && busy() === 0, "stopping an app with a window did not ask first");
            keys(Qt.Key_Escape);
            t.wait(300);
            want(scene.activeFocusItem === list && busy() === 0, "leaving the question did not go back to the list, or stopped it");
            keys(Qt.Key_Down, Qt.Key_Delete, Qt.Key_Return);
            want(/^Hold to stop Vite/.test(on()) && busy() === 0, "a tap on a server's Stop stopped it, or Del never went there");
            t.keyPress(Qt.Key_Return);
            t.wait(Theme.holdMs + 250);
            t.keyRelease(Qt.Key_Return);
            want(busy() === 1, "holding a server's Stop never stopped it");
            keys(Qt.Key_S);
            want(Running.filter === "s" && Running.sort.by === "", "a letter did something else than search");
            keys(Qt.Key_Escape);
            want(Running.filter === "" && Island.panel === "system", "Esc did not take back just the search");
        }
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
            const id = panel.id || panel.name;
            Island.open(id, "", "key");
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
            console.log("PANEL_WALK " + panel.name + " " + stops.length + " stops: " + stops.slice(0, 40).map(s => String(s.Accessible.name || "?")).join(" | "));
            if (panel.check) panel.check(faults);
            const deep = scene.activeFocusItem;
            for (let i = 0; i < 4 && Island.panel === id; i++) t.keyClick(Qt.Key_Escape);
            if (Island.panel === id) faults.push("Esc never closed it (from " + scene.label(deep) + ")");
            Island.close();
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
