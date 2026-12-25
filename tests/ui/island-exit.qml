import QtQuick
import QtTest
import Quickshell
import qs.config
import qs.services
import qs.modules.island

ShellRoot {
    id: root
    IslandBar {}
    TestCase { id: driver; name: "IslandDismiss"; when: false }
    function hidden(it) {
        if (!it) return null;
        if (typeof it.hiddenMenuItems === "function") return it;
        for (const child of it.children || []) {
            const found = hidden(child);
            if (found) return found;
        }
        return null;
    }
    function checkMenu() {
        Island.rehearseHiddenMarks = ["shelf", "agents", "limits"];
        Island.peekScreen = win.screenName;
        Island.peek = true;
        win.full = true;
        driver.wait(700);
        const chip = hidden(win.hoverLoader.item);
        if (!chip || !chip.visible) return "no Show button";
        const menu = chip.popup;
        driver.mouseMove(chip, chip.width/2, chip.height/2);
        driver.wait(420);
        if (!menu.open || !menu.preview || menu.pinned) return "hover did not preview";
        driver.mouseClick(chip, chip.width/2, chip.height/2);
        driver.wait(100);
        if (!menu.pinned || win.menus !== 1) return "click did not pin preview";
        driver.mouseMove(win.contentItem, 1, win.contentItem.height - 1);
        driver.wait(800);
        if (!menu.pinned || !win.grown) return "lost pinned menu";
        driver.mouseClick(chip, chip.width/2, chip.height/2);
        driver.wait(330);
        if (menu.open || win.menus !== 0) return "toggle reopened under pointer";
        chip.activate();
        driver.wait(200);
        if (!menu.pinned || !menu.byKeys) return "keys did not pin";
        const row = menu.rowAt(1);
        if (!row || !row.can) return "first hidden item is missing";
        row.activated();
        driver.wait(200);
        if (!menu.open || Island.rehearseHiddenMarks.includes("agents")) return "selective restore failed";
        const all = menu.rowAt(menu.items.length-1);
        if (!all) return "no Show all";
        all.activated();
        driver.wait(200);
        if (menu.open || win.menus || Island.rehearseHiddenMarks.length) return "Show all failed";
        return "";
    }
    function checkCatch(what, top) {
        const c = win.contentItem, x = c.width / 2, tall = () => win.frame.height;
        const show = () => { if (what === "menu") Island.openNotchMenu(win.screenName); else { Island.screen = win.screenName; Island.via = "key"; Island.panel = what; } };
        const shut = () => { Island.close(); Island.closeNotchMenu(); driver.wait(900); };
        const open = () => what === "menu" ? win.notchMenuOpen : win.panelHere;
        const at = y => driver.mouseMove(c, x, y, -1, Qt.LeftButton);
        show(); driver.wait(1200);
        const full = tall();
        shut();
        for (let go = 0; go < 12; go++) {
            show();
            for (let i = 0; i < 40 && tall() < full * 0.4; i++) driver.wait(8);
            const y = top ? 10 : Math.round(tall() / 2), was = tall();
            driver.mousePress(c, x, y); at(y + 3); at(y + 6);
            const h = tall();
            if (was > full * 0.9 || !win.drag.held) { driver.mouseRelease(c, x, y); shut(); continue; }
            if (h < was - 8) return what + " jumped when caught while opening (" + was + " to " + h + ")";
            driver.wait(200);
            if (Math.abs(tall() - h) > 1) return what + " kept opening under the hand (" + h + " to " + tall() + ")";
            at(y + 26);
            if (Math.abs(tall() - h - 20) > 1) return what + " caught while opening does not follow (" + h + " to " + tall() + ")";
            driver.wait(180);
            driver.mouseRelease(c, x, y + 26); driver.wait(1000);
            if (!open() || Math.abs(tall() - full) > 1) return what + " let go while opening did not finish (" + tall() + " of " + full + ")";
            shut();
            show(); driver.wait(60);
            driver.mousePress(c, x, y); at(y - 3); at(y - 6);
            const caught = win.drag.held;
            driver.wait(900);
            if (caught && !win.drag.held) return what + " slipped out of the hand once it had opened";
            for (let i = 1; i <= 6; i++) { at(y - 6 - i * 12); driver.wait(8); }
            driver.mouseRelease(c, x, y - 78);
            if (!top && caught && open()) return what + " caught while opening could not be flicked away";
            shut();
            return "";
        }
        return what + " was never caught while opening";
    }
    function checkView() {
        const c = win.contentItem, x = c.width / 2, tall = () => win.frame.height;
        const at = y => driver.mouseMove(c, x, y, -1, Qt.LeftButton);
        for (let go = 0; go < 12; go++) {
            at(60);
            win.pushed = false; win.full = true; win.grown = true; driver.wait(1200);
            const full = tall(), edge = full - 8;
            driver.mousePress(c, x, edge);
            for (let i = 1; i <= 5; i++) { at(edge - i * 12); driver.wait(8); }
            driver.mouseRelease(c, x, edge - 60);
            const out = !win.grown;
            driver.mouseMove(c, x, 20); driver.wait(16);
            driver.mousePress(c, x, 20); at(17); at(14);
            const h = tall(), held = win.drag.held;
            if (!out || !win.grown || !held) { driver.mouseRelease(c, x, 14); driver.wait(900); continue; }
            driver.wait(200);
            if (Math.abs(tall() - h) > 1) return "the hover view kept moving under the hand (" + h + " to " + tall() + ")";
            driver.mouseRelease(c, x, 14); driver.wait(200);
            if (win.drag.held) return "the hover view was never let go";
            driver.wait(1000);
            return win.grown && Math.abs(tall() - full) > 1 ? "the hover view stayed half open (" + tall() + " of " + full + ")" : "";
        }
        return "the hover view was never caught on its way out";
    }
    property var win
    property int index: 0
    property string phase: "setup"
    property var frames: []
    property var home
    property int failures: 0
    property int settling: 0
    readonly property var cases: [
        ["launcher", "minimal", "key"],
        ["launcher", "minimal", "key", "near"],
        ["launcher", "minimal", "key", "fast"],
        ["launcher", "minimal", "pointer", "hover"],
        ["settings", "minimal", "key", "hover"],
        ["launcher", "full", "key"],
        ["controls", "auto", "key"],
        ["calendar", "full", "pointer"],
        ["launcher", "minimal", "key", "late"],
        ["launcher", "minimal", "key", "swipe"]
    ]
    function sample() {
        return [win.shapeW, Math.round(win.frame.height), Math.round(win.targetW), Math.round(win.targetH),
                Number(win.hovered), Number(win.near), Number(win.grown), Number(win.restRow.compact), Number(win.pushed)];
    }
    FrameAnimation {
        running: root.phase === "close"
        onTriggered: {
            const f = root.sample();
            if (!root.frames.length || f.join() !== root.frames[root.frames.length-1].join()) root.frames.push(f);
        }
    }
    Timer {
        id: tick
        running: true
        interval: 700
        function next(phase, ms) { root.phase = phase; interval = ms; restart(); }
        onTriggered: {
            const c = root.cases[root.index];
            if (!root.win) {
                root.win = RehearsalWindows.store.list.find(w => w && w.restRow);
                if (!root.win) { console.log("UI_SMOKE_FAILED: no island"); Qt.quit(); return; }
                Settings.set("bar","island");
                Settings.set("islandSplit",true);
                Settings.set("islandStyle","notch");
                Settings.set("hoverDelay",220);
            }
            const w = root.win;
            if (root.phase === "setup") {
                Settings.set("islandStyle",root.index >= 5 && root.index <= 7 ? "floating" : "notch");
                Settings.set("islandRest",c[1]);
                w.near = false;
                w.hovered = false;
                w.pushed = false;
                w.grown = false;
                root.settling = 0;
                next("open",650);
            } else if (root.phase === "open") {
                root.home = root.sample();
                if (Math.abs(root.home[0] - root.home[2]) > 1 || root.home[1] !== root.home[3]) {
                    if (++root.settling <= 20) { next("open", 50); return; }
                    console.log("UI_SMOKE_FAILED: initial bar never settled");
                    Qt.quit();
                    return;
                }
                Island.screen = w.screenName;
                Island.via = c[2];
                Island.panel = c[0];
                if (c[3] === "near" || c[3] === "hover") w.near = true;
                if (c[3] === "hover") { w.holdCompact = false; w.hovered = true; }
                next("dismiss",c[3] === "fast" ? 45 : 720);
            } else if (root.phase === "dismiss") {
                root.frames = [root.sample()];
                if (c[3] === "swipe") { w.drag.take(0, -1); w.drag.follow(0, -130); w.drag.release(3); }
                else Island.close();
                if (c[3] === "late") late.restart();
                if (c[3] === "hover" || c[3] === "late") leave.restart();
                next("close",950);
            } else {
                const f = root.sample();
                const path = root.frames.concat([f]);
                const bounce = path.some((a,i) => i && (a[0] > path[i-1][0] || a[1] > path[i-1][1]));
                const drift = path.slice(1).some(a => Math.abs(a[2] - root.home[2]) > 1 || a[3] !== root.home[3]);
                const failed = drift || bounce || f[0] !== root.home[0] || f[1] !== root.home[1] || w.panelHere;
                console.log("EXIT_TRACE",root.index,c.join("/"),failed?"FAIL":"PASS",JSON.stringify(root.home),JSON.stringify(path));
                if (failed) root.failures++;
                if (++root.index < root.cases.length) next("setup",50);
                else {
                    root.phase = "menu";
                    const reason = root.checkMenu() || (Theme.reduceMotion ? "" : root.checkCatch("controls", false) || root.checkView() || root.checkCatch("launcher", false) || root.checkCatch("controls", true) || root.checkCatch("menu", false) || root.checkCatch("menu", true));
                    console.log(root.failures || reason ? "UI_SMOKE_FAILED: " + (reason || root.failures + " landings changed direction or target") : "UI_SMOKE_CAPTURED");
                    Qt.quit();
                }
            }
        }
    }
    Timer { id: late; interval: 70; onTriggered: { root.win.holdCompact = root.win.restRow.compact; root.win.hovered = true; } }
    Timer { id: leave; interval: 375; onTriggered: { root.win.hovered = false; root.win.pushed = false; } }
}
