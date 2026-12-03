import QtQuick
import QtTest
import Quickshell
import qs.config
import qs.services
import qs.modules.island

ShellRoot {
    id: root
    IslandBar {}
    TestCase { id: t; name: "DialogScrim"; when: false }

    readonly property var modes: ["notch", "floating"]
    property int modeAt: 0
    property int step: 0
    property var win: null
    property var bt: null
    property var dialog: null
    property var scrim: null
    property real grewFrom: 0
    property int followed: 0

    function fail(why) { console.log("UI_SMOKE_FAILED: " + why); Qt.quit(); }
    function find(it, test) {
        if (!it) return null;
        if (test(it)) return it;
        for (const c of it.children || []) { const f = root.find(c, test); if (f) return f; }
        return null;
    }
    function box(it, x, y, w, h) {
        const r = it.mapToItem(root.win.contentItem, x, y, w, h);
        return [Math.round(r.x * 10) / 10, Math.round(r.y * 10) / 10, Math.round(r.width * 10) / 10, Math.round(r.height * 10) / 10];
    }
    function same(a, b) { return a.every((v, i) => Math.abs(v - b[i]) <= 0.5); }
    function device(i) {
        return { name: i === 0 ? "WF-C510" : "Device " + i, address: "AA:BB:CC:DD:EE:0" + i, icon: "audio-headphones", paired: true,
                 connected: false, trusted: true, batteryAvailable: false, battery: 0, state: 0, pairing: false, forget: function() {} };
    }
    function drawn() {
        const body = root.scrim.parent;
        if (root.modes[root.modeAt] === "notch") {
            const shape = root.find(body.parent, c => c.parent === body.parent && c.capH !== undefined && c.visible);
            if (!shape) return null;
            return root.box(shape, shape.ear, 0, shape.w, shape.h);
        }
        const card = root.find(body.parent, c => c.parent === body.parent && c.sheen !== undefined && c.visible);
        return card ? root.box(card, 0, 0, card.width, card.height) : null;
    }
    function checkCover(when) {
        const body = root.scrim.parent;
        const s = root.box(root.scrim, 0, 0, root.scrim.width, root.scrim.height);
        const b = root.box(body, 0, 0, body.width, body.height);
        const d = root.drawn();
        if (!d) { root.fail(root.modes[root.modeAt] + ": no drawn island shape to compare with"); return null; }
        if (!root.same(s, b) || !root.same(s, d)) {
            root.fail(root.modes[root.modeAt] + " " + when + ": the scrim covers " + s + ", the island draws " + d + " (body " + b + ")");
            return null;
        }
        return s;
    }
    property var before: null
    function picture(name) {
        const img = t.grabImage(root.win.contentItem);
        img.save("/out/" + name + ".png");
        return img;
    }
    function compare(open, panel, card) {
        const w = root.win.contentItem.width, h = root.win.contentItem.height;
        const inside = (x, y, m) => x >= panel[0] - m && x < panel[0] + panel[2] + m && y >= panel[1] - m && y < panel[1] + panel[3] + m;
        let outside = 0, darker = 0, within = 0;
        for (let y = 1; y < h; y += 3) {
            for (let x = 1; x < w; x += 3) {
                const a = root.before.pixel(x, y), b = open.pixel(x, y);
                const moved = Math.abs(a.r - b.r) + Math.abs(a.g - b.g) + Math.abs(a.b - b.b) + Math.abs(a.a - b.a) > 8 / 255;
                if (!inside(x, y, 1)) { if (moved) outside++; }
                else if (inside(x, y, -panel[3] * 0.1) && !(x >= card[0] - 2 && x < card[0] + card[2] + 2 && y >= card[1] - 2 && y < card[1] + card[3] + 2)) { within++; if (b.r + b.g + b.b < a.r + a.g + a.b - 1 / 255 || !moved) darker++; }
            }
        }
        return { outside: outside, darker: darker, within: within };
    }
    Timer {
        id: follow
        interval: 16; repeat: true
        onTriggered: {
            const b = root.checkCover("while it grows");
            if (!b) { stop(); return; }
            if (b[3] > root.grewFrom + 1) root.followed++;
        }
    }

    Timer {
        id: tick
        interval: 700; running: true; repeat: true
        onTriggered: {
            root.step++;
            const mode = root.modes[root.modeAt];
            if (root.step === 1) {
                const wins = RehearsalWindows.store.list.filter(w => w && w.contentItem);
                if (!wins.length) { root.fail("the island opened no window"); return; }
                root.win = wins[0];
                if (!Settings.set("islandStyle", mode)) { root.fail("islandStyle " + mode + " refused"); return; }
            } else if (root.step === 2) {
                Island.screen = Quickshell.screens[0].name;
                Notifs.centerTab = "controls";
                Island.panel = "controls";
            } else if (root.step === 4) {
                const d = root.find(root.win.contentItem, c => typeof c.openModule === "function");
                if (!d) { root.fail("no Controls view in the island"); return; }
                d.openModule("bluetooth");
            } else if (root.step === 6) {
                root.bt = root.find(root.win.contentItem, c => typeof c.requestForget === "function" && c.stage !== undefined && c.visible);
                if (!root.bt) { root.fail("no Bluetooth list in the island"); return; }
                root.bt.stage = { adapter: { enabled: true, discovering: false }, devices: [root.device(0)] };
            } else if (root.step === 8) {
                root.scrim = root.find(root.win.contentItem, c => c.isScrim === true);
                if (!root.scrim) { root.fail("the island has no scrim"); return; }
                if (root.scrim.visible) { root.fail(mode + ": the scrim shows with no dialog open"); return; }
                root.before = root.picture(mode + "-before");
                root.bt.requestForget(root.bt.devices[0]);
            } else if (root.step === 9) {
                root.dialog = Array.from(root.bt.resources).find(r => r.heldScrim !== undefined) || null;
                if (!root.dialog || !root.dialog.visible) { root.fail(mode + ": the forget dialog did not open"); return; }
                if (root.dialog.heldScrim !== root.scrim) { root.fail(mode + ": the dialog dims something other than the island"); return; }
                const overlay = root.dialog.contentItem.parent.parent;
                for (const c of overlay.children) {
                    if (c === root.dialog.contentItem.parent) continue;
                    if (c.visible && root.find(c, k => k.visible && k.color !== undefined && k.color.a > 0)) { root.fail(mode + ": the window overlay draws a dim of its own"); return; }
                }
                const s = root.checkCover("open");
                if (!s) return;
                const card = root.dialog.background;
                const seen = root.compare(root.picture(mode + "-open"), s, root.box(card, 0, 0, card.width, card.height));
                console.log("DIALOG_SCRIM " + JSON.stringify({ mode: mode, panel: s, seen: seen }));
                if (seen.outside > 0) { root.fail(mode + ": the dialog changed " + seen.outside + " sampled pixels outside the panel"); return; }
                if (seen.darker < seen.within * 0.98) { root.fail(mode + ": the panel was not dimmed under the dialog (" + seen.darker + " of " + seen.within + ")"); return; }
                root.grewFrom = s[3];
                root.followed = 0;
                root.bt.stage = { adapter: { enabled: true, discovering: false }, devices: [0, 1, 2, 3, 4].map(i => root.device(i)) };
                follow.start();
            } else if (root.step === 11) {
                follow.stop();
                if (root.followed < 2) { root.fail(mode + ": the panel did not grow while the dialog was open (" + root.followed + " frames)"); return; }
                root.dialog.reject();
            } else if (root.step === 12) {
                if (root.scrim.holds !== 0 || root.scrim.visible) { root.fail(mode + ": the scrim stayed after the dialog closed"); return; }
                Island.close();
            } else if (root.step === 13) {
                if (++root.modeAt >= root.modes.length) {
                    console.log("UI_SMOKE_CAPTURED");
                    Qt.quit();
                    return;
                }
                root.step = 0;
            }
        }
    }
}
