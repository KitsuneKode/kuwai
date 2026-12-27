pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.config
import "commandDone.mjs" as Logic

Singleton {
    id: root

    property var recent: []
    property bool heard: false
    readonly property bool saysIt: heard && Settings.commandDoneAfter > 0

    IpcHandler {
        target: "command"
        function progress(json: string): void { root.updateProgress(json); }
        function done(json: string): void { root.arrive(json); }
    }

    function updateProgress(json) {
        let d;
        try { d = JSON.parse(json); } catch (_) { return; }
        if (!d || !Number.isSafeInteger(d.pid) || !Number.isSafeInteger(d.window) || !Number.isFinite(d.seconds)) return;
        const f = Logic.parseFinish(JSON.stringify({ pid: d.pid, window: d.window, socket: d.socket,
            status: 0, seconds: d.seconds, command: d.command }), Date.now());
        if (!f) return;
        const key = f.pid + ":" + f.window;
        const active = Moments.now?.progressKey === key;
        if (d.percent === null) {
            Moments.queue = Moments.queue.filter(q => q.m.progressKey !== key);
            if (active) Moments.dismissNow();
            return;
        }
        if (!Number.isInteger(d.percent) || d.percent < 0 || d.percent > 100 || Notifs.sharing
            || !Logic.worthShowing(f, Settings.commandDoneAfter, { away: Saver.away })
            || (Moments.now && !active) || Moments.queue.length || Moments.covered) return;
        const label = /^[a-z]{2,12}$/.test(f.command) ? f.command : "Terminal";
        const value = d.percent + "%";
        Moments.show({ kind: "command", glyph: "terminal", label, value, progressKey: key,
            tone: Theme.accent, valueTone: Theme.textPrimary, ring: -1, spoken: label + " " + value,
            at: active ? Moments.now.at : f.at, go: () => root.jump(f) }, Logic.SHOW_MS);
    }
    function pending() {
        return (!!Moments.now && Moments.now.kind === "command") || Moments.queue.some(q => q.m && q.m.kind === "command");
    }
    function arrive(json) {
        const f = Logic.parseFinish(json, Date.now());
        if (!f) return;
        heard = true;
        if (!Logic.worthShowing(f, Settings.commandDoneAfter, { away: Saver.away })) return;
        if (Moments.queue.some(q => q.m.progressKey)) Moments.queue = Moments.queue.filter(q => !q.m.progressKey);
        recent = Logic.gather(recent, f, pending());
        const m = Logic.momentFor(recent);
        if (!m) return;
        const go = Logic.target(recent);
        const shown = Object.assign({}, m, {
            tone: m.tone === "error" ? Theme.red : Theme.green,
            valueTone: m.valueTone === "error" ? Theme.red : Theme.textSecondary,
            ring: -1,
            go: () => root.jump(go),
            dismiss: () => { root.recent = []; }
        });
        Moments.show(shown, Logic.showFor(m));
    }
    function jump(f) {
        recent = [];
        if (!f) return;
        Island.closeSpecial();
        Hyprland.dispatch("hl.dsp.focus({window = 'pid:" + Math.floor(Number(f.pid)) + "'})");
        if (!f.socket) return;
        const p = focuser.createObject(root, { command: ["kitten", "@", "--to", f.socket, "focus-window", "--match", "id:" + Math.floor(Number(f.window))] });
        p.running = true;
    }
    Component { id: focuser; Process { onExited: destroy() } }
    Connections {
        target: Moments
        function onNowChanged() { if (!root.pending()) root.recent = []; }
    }
}
