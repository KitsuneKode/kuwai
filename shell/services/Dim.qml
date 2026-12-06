pragma Singleton

// Dim: every screen down while you're away, back to exactly where it was when
// you return. One place for it: the idle dim (Idle, Caffeine off) and the
// screensaver's ten-minute dim (Caffeine on) both call down()/up().
//
// Down is as low as each screen goes and stays lit: 1 on the laptop's panel,
// 0 on a monitor (DDC; it still shows at 0). Nothing goes up to "dim". It
// goes through bin/kuwai-brightness, so external monitors (DDC) dim too
// and the brightness controller keeps knowing the real level (brightnessctl
// behind its back left the laptop panel only, and the controller stale).
//
// Up sets each screen back, reads it again 3 s later and sets what didn't
// take (a DDC write can be dropped), twice at most. The levels are written
// to a file first, so a shell restart while dimmed restores them on start.
// (No braces before the pragma: Quickshell's scanner stops at the first.)

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

Singleton {
    id: root

    readonly property string ctl: Paths.bin + "/kuwai-brightness"
    readonly property string file: Paths.runtime + "/kuwai/saver-dim.json"
    function floorOf(o) { return o && o.bus !== null && o.bus !== undefined ? 0 : 1; }

    property bool dimmed: false
    property bool wanted: false          // down() asked, up() not yet
    property var owners: ({})
    // The levels before dimming, in memory: FileView doesn't hand back what
    // setText() just wrote (text() stayed empty), so wake restored nothing.
    // The file is only for a restart while dimmed.
    property var was: null

    function down(who) {
        const key = String(who || "default");
        const next = Object.assign({}, owners);
        next[key] = true;
        owners = next;
        if (wanted) return;
        wanted = true;
        reading.running = true;
    }
    function up(who) {
        if (who !== undefined && who !== null && String(who) !== "") {
            const next = Object.assign({}, owners);
            delete next[String(who)];
            owners = next;
            if (Object.keys(next).length > 0) return;
        } else if (Object.keys(owners).length > 0) {
            const next = Object.assign({}, owners);
            delete next["default"];
            owners = next;
            if (Object.keys(next).length > 0) return;
        }
        wanted = false;
        let w = was;
        if (!w) try { w = JSON.parse(saved.text() || "null"); } catch (e) {}
        was = null;
        dimmed = false;
        if (!w) return;
        for (const name in w) set(name, w[name]);
        // The file stays until the read-back confirms the levels are back
        // (check): deleted at once, a dim that came before the restore landed
        // took the dimmed level as yours, and restarts compounded it (30 → 12
        // → 5 → 2 → 1 %).
        check.want = w;
        check.tries = 0;
        checkLater.restart();
    }
    function set(name, v) { Quickshell.execDetached([ctl, "--output", name, "set", String(v)]); }

    Process {
        id: reading
        command: [root.ctl, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                let st = null;
                try { st = JSON.parse(text); } catch (e) { return; }
                if (!root.wanted || root.dimmed || !st || !st.outputs) return;   // back already
                // A dim not yet undone (a restart while dimmed, its restore
                // still landing): those saved levels are yours, not what the
                // screen shows now. Never dim from a dimmed level.
                let prior = null;
                saved.reload();
                try { prior = JSON.parse(saved.text() || "null"); } catch (e) {}
                const w = {};
                for (const name in st.outputs) {
                    const now = st.outputs[name].value;
                    if (typeof now !== "number") continue;
                    const v = prior && typeof prior[name] === "number" && prior[name] > now ? prior[name] : now;
                    if (root.floorOf(st.outputs[name]) < now) w[name] = v;
                }
                if (!Object.keys(w).length) return;
                root.was = w;
                saved.setText(JSON.stringify(w));
                root.dimmed = true;
                for (const name in w) root.set(name, root.floorOf(st.outputs[name]));
            }
        }
    }
    FileView { id: saved; path: root.file; printErrors: false; blockLoading: true }

    // Did it take? Read back, set again what didn't (twice at most).
    Timer { id: checkLater; interval: 3000; onTriggered: check.running = true }
    Process {
        id: check
        property var want: null
        property int tries: 0
        command: [root.ctl, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                const want = check.want;
                let st = null;
                try { st = JSON.parse(text); } catch (e) {}
                if (!want || root.dimmed) return;
                if (!st || !st.outputs) { if (++check.tries < 2) checkLater.restart(); return; }
                let off = 0;
                const missing = {};
                for (const name in want) {
                    const o = st.outputs[name];
                    if (!o) { missing[name] = want[name]; continue; }
                    if (o.pending !== null && o.pending !== undefined) off++;   // still writing: look again
                    else if (o.value !== want[name]) { off++; root.set(name, want[name]); }
                }
                if (off && ++check.tries < 2) checkLater.restart();
                else {
                    check.want = null;
                    if (root.dimmed) return;
                    if (Object.keys(missing).length) saved.setText(JSON.stringify(missing));
                    else Quickshell.execDetached(["rm", "-f", root.file]);
                }
            }
        }
    }

    // Dimmed when the last shell went: put it back.
    Component.onCompleted: if (saved.text() !== "") up()
    Connections { target: Quickshell; function onScreensChanged() { if (!root.dimmed && saved.text() !== "") screensBack.restart(); } }
    Timer { id: screensBack; interval: 2000; onTriggered: { saved.reload(); if (!root.dimmed && saved.text() !== "") root.up(); } }
}
