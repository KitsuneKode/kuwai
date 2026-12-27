pragma Singleton

import QtQuick
import Quickshell
import qs.config
import Quickshell.Io
import "timerLogic.mjs" as T

Singleton {
    id: root

    property var timers: []
    readonly property var next: timers.length ? timers[0] : null
    property int chosen: 0
    readonly property var running: timers.filter(t => !t.pausedAt)
    property real now: Date.now()
    onTimersChanged: now = Date.now()

    readonly property var presets: T.PRESETS
    function parse(s) { return T.parse(s); }
    function label(secs) { return T.label(secs); }
    function clock(secs) { return T.clock(secs); }
    function fromParts(h, m, s) { return T.fromParts(h, m, s); }
    function toParts(secs) { return T.toParts(secs); }
    function start(secs, name) {
        if (!(secs > 0)) return;
        const t = Date.now();
        timers = T.order([...timers, { id: t, label: name || T.label(secs), start: t, end: t + secs * 1000 }]);
        save();
    }
    function cancel(id) { timers = timers.filter(t => t.id !== id); save(); }
    function find(id) { return timers.find(t => t.id === id) || null; }
    function pause(id) { timers = T.pause(timers, id, Date.now()); save(); }
    function resume(id) { timers = T.resume(timers, id, Date.now()); save(); }
    function toggle(id) { const t = find(id); if (!t) return; if (t.pausedAt) resume(id); else pause(id); }
    function addMinute(id) { timers = T.extend(timers, id, 60); save(); }

    readonly property var pomo: { const t = timers.find(x => x.pomo); return t ? t : null; }
    readonly property int pomoRounds: T.POMO_ROUNDS
    function phaseName(p) { return p ? T.pomoPhaseName(p) : ""; }
    function pomoStep(round, phase) {
        const step = T.pomoStep(round, phase);
        const t = Date.now();
        timers = T.order([...timers.filter(x => !x.pomo), { id: t, label: step.name, start: t, end: t + step.secs * 1000, pomo: { round: round, phase: phase } }]);
        save();
    }
    function startPomo() { if (!pomo) pomoStep(1, "work"); }
    function stopPomo() { timers = timers.filter(t => !t.pomo); save(); }
    function nextPhase() {
        const p = pomo ? pomo.pomo : null;
        if (!p) return;
        const n = T.pomoNext(p);
        pomoStep(n.round, n.phase);
    }
    onFinished: t => {
        if (!t.pomo) return;
        const n = T.pomoNext(t.pomo);
        pomoStep(n.round, n.phase);
    }
    function remaining(t) { return T.remaining(t, now); }
    function fraction(t) { return T.fraction(t, now); }

    signal finished(var t)
    Timer {
        interval: T.tickDelay(root.running[0]?.end || 0, root.now, Saver.screensOff ? Theme.panelPollMs : 0)
        repeat: true
        running: root.running.length > 0
        onTriggered: {
            root.now = Date.now();
            const r = T.due(root.timers, root.now);
            if (!r.done.length) return;
            root.timers = r.left;
            root.save();
            Sound.ring(r.done.some(t => !t.pomo) ? "timer" : "phase");
            for (const t of r.done) root.finished(t);
        }
    }

    readonly property string file: Paths.runtime + "/kuwai/timers.json"
    property bool loaded: false
    FileView {
        id: store
        path: root.file
        printErrors: false
        onLoaded: { try { root.timers = T.order((JSON.parse(text()) || []).filter(t => t.pausedAt || t.end > Date.now() - 3600000)); } catch (e) {} root.loaded = true; }
        onLoadFailed: root.loaded = true
    }
    function save() { if (loaded) store.setText(JSON.stringify(timers)); }

    IpcHandler {
        target: "timer"
        function start(spec: string, name: string): string {
            const s = root.parse(spec);
            if (!s) return "can't read " + spec;
            root.start(s, name);
            return "timer: " + root.label(s);
        }
        function cancel(): void { if (root.next) root.cancel(root.next.id); }
        function drop(id: string): bool { if (!root.find(Number(id))) return false; root.cancel(Number(id)); return true; }
        function pause(): void { if (root.next) root.toggle(root.next.id); }
        function more(): void { if (root.next) root.addMinute(root.next.id); }
        function list(): string { return JSON.stringify(root.timers); }
        function pomodoro(): string { if (root.pomo) { root.stopPomo(); return "pomodoro stopped"; } root.startPomo(); return "pomodoro: 25 min focus"; }
    }
}
