import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.components
import qs.config
import qs.services
import qs.modules.island

ShellRoot {
    Window {
        id: scene
        visible: true
        width: 600; height: 460
        color: Theme.glassSolid
        FocusScope {
            id: host
            focus: true
            width: 560; height: 440
            property PanelKeys keys: PanelKeys { scope: loader }
            Keys.onPressed: e => { if (keys.handle(e, scene)) e.accepted = true; }
            Connections { target: scene; function onActiveFocusItemChanged() { host.keys.reveal(scene.activeFocusItem); } }
            Loader { id: loader; anchors.fill: parent; focus: true; active: false; sourceComponent: UpdatesPanel {} }
        }
        Component { id: agents; AgentsPanel {} }
        function checkAgents() {
            loader.active = false;
            Notifs.shareKnown = true;
            Notifs.dndMute = false;
            Agents.desktopPinned = true;
            Agents.desktopFeed = [];
            Kittymux.feedPinned = true;
            Kittymux.feed = { version: 1, agents: [] };
            T3Code.alive = true;
            T3Code.lastGoodAt = Date.now();
            const items = [];
            for (let i = 0; i < 38; i++) items.push({ thread: "task" + i, run: "r" + i, status: "completed", title: "Result " + i, project: "Lab", at: new Date(Date.now() - i * 1000).toISOString() });
            T3Code.rawItems = items;
            Agents.lookedAt = 0;
            Agents.seenKeys = [];
            scene.height = Theme.panelMaxH;
            host.height = scene.height;
            loader.sourceComponent = agents;
            loader.active = true;
            t.wait(500);
            if (Agents.finished < 34 || Agents.finished >= 38) return "visible results counted " + Agents.finished;
            const panel = loader.item;
            if (panel.rows.length !== 5 || !panel.rows[4].title.includes("34 new")) return "unseen fold";
            t.keyClick(Qt.Key_Backspace, Qt.ControlModifier | Qt.ShiftModifier);
            t.wait(300);
            if (Agents.finished || Agents.sessions.length || Agents.undoKeys[0]?.length !== 38) return "batch clear";
            panel.forceActiveFocus();
            t.keyClick(Qt.Key_Z, Qt.ControlModifier);
            t.wait(300);
            if (Agents.sessions.length !== 38 || Agents.finished < 34) return "batch undo";
            const ask = { thread: "child", title: "Review", parentTitle: "Filter", status: "waiting", ask: "question", askId: "q1" };
            T3Code.rawItems = [ask, Object.assign({}, ask, {askId:"q2"})];
            t.wait(200);
            if (Agents.needN !== 2 || panel.rows.length !== 2 || Agents.stack("needs").length !== 2) return "two requests";
            panel.choose(1);
            T3Code.rawItems = [T3Code.rawItems[1]];
            t.wait(200);
            if (Agents.needN !== 1 || panel.sel !== 0 || panel.rows[0].item.askId !== "q2") return "resolved request";
            T3Code.rawItems = [{ thread: "home", status: "running", title: "Filter", helpers: [{thread:"child",title:"Review",status:"running"}] }];
            t.wait(200);
            panel.forceActiveFocus();
            t.keyClick(Qt.Key_Right);
            t.wait(200);
            if (panel.rows.length !== 2 || !panel.rows[1].helper || Agents.needN || Agents.workN !== 1) return "show helpers";
            t.keyClick(Qt.Key_Left);
            t.wait(200);
            if (panel.rows.length !== 1) return "fold helpers";
            T3Code.rawItems = [Object.assign({}, T3Code.rawItems[0], {helpers:items})];
            t.wait(200);
            t.keyClick(Qt.Key_Right);
            t.wait(200);
            t.keyClick(Qt.Key_End);
            t.wait(200);
            const list = panel.keyMap.home;
            if (panel.sel !== 38 || list.currentItem?.index !== 38 || !scene.inView(list.currentItem, list)) return "last helper off screen";
            t.keyClick(Qt.Key_Up);
            t.wait(200);
            const chosen = list.currentItem;
            if (chosen.index !== 37 || chosen.y + chosen.height > list.contentY + list.height - Theme.sp(Theme.s5)) return "chosen helper in fade";
            return "";
        }
        TestCase { id: t; name: "PanelKeys"; when: false }
        function fail(r) { console.log("UI_SMOKE_FAILED: " + r); Qt.quit(); }
        function inView(it, f) {
            const r = it.mapToItem(f, 0, 0);
            return r.y >= -1 && r.y + it.height <= f.height + 1;
        }
        Timer {
            interval: 400; running: true
            onTriggered: {
                const repo = [];
                for (let i = 0; i < 40; i++) repo.push({ name: "package-" + i, old: "1.0." + i + "-1", new: "1.0." + (i + 1) + "-1", repo: "extra" });
                Updates.data = { checkedAt: Date.now() - 600000, repo: repo, aur: [], repoError: false, lastUpgrade: Date.now() - 86400000,
                                 news: [], freeBytes: 48000000000, power: { ac: true, battery: 100 }, kernel: false, flatpak: [] };
                loader.active = true;
                t.wait(300);
                loader.item.showAllRepo = true;
                t.wait(600);
                const f = host.keys.mainFlick();
                if (!f) { scene.fail("the Updates list does not scroll with 40 packages"); return; }
                host.forceActiveFocus();
                t.keyClick(Qt.Key_PageDown);
                if (f.contentY <= 0) { scene.fail("PageDown did not scroll the list"); return; }
                t.keyClick(Qt.Key_End);
                if (Math.abs(f.contentY - (f.originY + f.contentHeight - f.height)) > 1) { scene.fail("End did not reach the bottom"); return; }
                t.keyClick(Qt.Key_Home);
                if (Math.abs(f.contentY - f.originY) > 1) { scene.fail("Home did not reach the top"); return; }
                const names = [];
                let update = false;
                for (let i = 0; i < 80; i++) {
                    t.keyClick(Qt.Key_Tab);
                    const it = scene.activeFocusItem;
                    if (!it || it === host) { scene.fail("Tab left the panel (" + i + ")"); return; }
                    const name = String(it.Accessible.name || "");
                    if (names.length && name === names[0] && names.length > 2) break;
                    names.push(name);
                    if (/^Update/.test(name)) update = true;
                    let p = it.parent; while (p && p !== f) p = p.parent;
                    if (p === f && !scene.inView(it, f)) { scene.fail("Tab reached " + name + " but left it out of view"); return; }
                }
                if (!update) { scene.fail("Tab never reached the Update button: " + names.join(" | ")); return; }
                t.keyClick(Qt.Key_Backtab);
                if (String(scene.activeFocusItem.Accessible.name) !== names[names.length - 1]) {
                    scene.fail("Shift+Tab did not go back (" + scene.activeFocusItem.Accessible.name + ")"); return;
                }
                console.log("PANEL_KEYS " + names.length + " stops: " + names.slice(0, 12).join(" | "));
                const issue = scene.checkAgents();
                if (issue) { scene.fail(issue); return; }
                console.log("UI_SMOKE_CAPTURED");
                Qt.quit();
            }
        }
    }
}
