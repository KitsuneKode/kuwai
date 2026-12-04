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
        function done(json: string): void { root.arrive(json); }
    }

    function pending() {
        return (!!Moments.now && Moments.now.kind === "command") || Moments.queue.some(q => q.m && q.m.kind === "command");
    }
    function arrive(json) {
        const f = Logic.parseFinish(json, Date.now());
        if (!f) return;
        heard = true;
        if (!Logic.worthShowing(f, Settings.commandDoneAfter, { away: Saver.away })) return;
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
