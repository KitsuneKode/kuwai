pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "alarmLogic.mjs" as A

Singleton {
    id: root

    property var items: []
    readonly property var next: A.next(items)
    readonly property var armed: items.filter(a => a.on)
    property var ringing: null
    property real ringStartedAt: 0
    property bool canWake: false
    readonly property int snoozeMinutes: A.SNOOZE_MIN

    function parse(input) { return A.parse(input, Date.now()); }
    function add(input) {
        const a = parse(input);
        if (!a) return null;
        items = A.add(items, a.hour, a.minute, a.label === "Alarm" ? "" : a.label, Date.now());
        save();
        return a;
    }
    function addAt(hour, minute, name) {
        items = A.add(items, hour, minute, name, Date.now());
        save();
        return items.find(a => a.hour === hour && a.minute === minute) || null;
    }
    function cancel(id) {
        if (ringing && ringing.id === id) stop();
        items = items.filter(i => i.id !== id);
        save();
    }
    function setOn(id, on) {
        if (!on && ringing && ringing.id === id) { stop(); return; }
        items = A.setOn(items, id, on, Date.now());
        save();
    }
    function rename(id, name) { items = A.rename(items, id, name); save(); }
    function nextAt(hour, minute) { return A.nextAt(hour, minute, Date.now()); }
    function to12(h) { return A.to12(h); }
    function to24(h, pm) { return A.to24(h, pm); }
    function timeOf(a) { const d = new Date(); d.setHours(a.hour, a.minute, 0, 0); return Dates.time(d); }

    function ring(a) {
        ringing = a;
        ringStartedAt = Date.now();
        Sound.ring("alarm");
        Moments.showCard({ key: "alarm", kind: "alarm", sticky: true, id: a.id, title: a.label,
                           sub: root.timeOf(a) + " · Alarm",
                           act: { secondary: ["Snooze", () => root.snooze(root.snoozeMinutes)], primary: ["Stop", () => root.stop()] } }, 5 * 60000);
    }
    Connections {
        target: Moments
        function onCardChanged() { if (root.ringing && !(Moments.card && Moments.card.key === "alarm")) root.stop(); }
    }
    function stop() {
        const a = ringing;
        ringing = null;
        Sound.hush("alarm");
        if (a) { items = A.stop(items, a.id); save(); }
        if (Moments.card && Moments.card.key === "alarm") Moments.dropCard();
    }
    function snooze(mins) {
        if (!ringing) return;
        const a = ringing;
        ringing = null;
        Sound.hush("alarm");
        items = A.snooze(items, a.id, mins, Date.now());
        save();
        if (Moments.card && Moments.card.key === "alarm") Moments.dropCard();
    }
    Timer {
        interval: 5000; repeat: true
        running: root.ringing !== null
        onTriggered: {
            if (Date.now() - root.ringStartedAt <= 5 * 60000) return;
            missed.createObject(root, { alarm: root.ringing });
            root.stop();
        }
    }
    Component {
        id: missed
        Process {
            property var alarm
            running: true
            command: [Paths.bin + "/kuwai-notify", "-a", "Alarm", "-i", "alarm-symbolic", "Alarm went unanswered", alarm.label + " · " + root.timeOf(alarm)]
            onExited: destroy()
        }
    }
    Timer {
        interval: 5000; repeat: true; triggeredOnStart: true
        running: root.armed.length > 0
        onTriggered: {
            const now = Date.now();
            const r = A.check(root.items, now, root.ringing ? root.ringing.id : -1);
            if (r.stale.length) {
                for (const a of r.stale)
                    Quickshell.execDetached([Paths.bin + "/kuwai-notify", "-a", "Alarm", "-i", "alarm-symbolic", "Missed alarm", a.label + " · " + root.timeOf(a)]);
                let left = root.items;
                for (const a of r.stale) left = A.stop(left, a.id);
                root.items = left;
                root.save();
            }
            if (root.ringing || !r.due) return;
            root.ring(r.due);
        }
    }

    // ── Kept, and the wake time for the RTC ──────────────────────────────
    readonly property string file: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/kuwai-data/alarms.json"
    // kuwai-wake once system/install has been run again after the rename;
    // until then the installed rice-wake (same helper, its old name).
    readonly property var wakeFiles: ["/var/lib/kuwai-wake/at", "/var/lib/rice-wake/at"]
    property bool loaded: false
    FileView {
        id: store
        atomicWrites: true
        path: root.file
        printErrors: false
        onLoaded: { try { const now = Date.now(); root.items = A.order((JSON.parse(text()) || []).map(a => A.normalize(a, now))); } catch (e) {} root.loaded = true; root.armWake(); }
        onLoadFailed: { root.loaded = true; root.armWake(); }
    }
    function save() {
        if (!loaded) return;
        mk.running = true;
        armWake();
    }
    Process { id: mk; command: ["mkdir", "-p", root.file.replace(/\/[^/]*$/, "")]; onExited: store.setText(JSON.stringify(root.items)) }
    // One number: the next alarm a minute early (time to resume), or 0.
    function armWake() {
        const t = next ? Math.floor(next.at / 1000) - 60 : 0;
        wake.command = ["sh", "-c", 'for f in "$2" "$3"; do [ -w "$f" ] && { printf %s "$1" > "$f"; exit 0; }; done; exit 3', "sh",
                        String(t > Date.now() / 1000 + 30 ? t : 0), wakeFiles[0], wakeFiles[1]];
        wake.running = true;
    }
    Process { id: wake; onExited: code => root.canWake = code === 0 }

    IpcHandler {
        target: "alarm"
        function add(text: string): string { const a = root.add(text); return a ? a.label + " · " + Dates.weekdayTime(a.at) + (root.canWake ? "" : " (install system/install to wake from sleep)") : "can't read a time in: " + text; }
        function list(): string { return JSON.stringify(root.items); }
        function clear(): void { root.items = []; root.save(); }
        function stop(): void { root.stop(); }
        function snooze(): void { root.snooze(root.snoozeMinutes); }
    }
}
