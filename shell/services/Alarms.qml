pragma Singleton

// Alarms: a time of day that rings until you stop it, through the lock
// screen too. "alarm 7:30", "alarm 6am gym" in the launcher, or
// `kuwai alarm 7:30 gym`. Kept in ~/.local/share/kuwai-data/alarms.json.
// Asleep: with system/install's kuwai-wake, the next alarm is written to
// /var/lib/kuwai-wake/at and the RTC wakes the laptop for it (without it,
// alarms ring when the laptop is next awake, and the island says so).
// (No braces before the pragma: Quickshell's scanner stops at the first.)

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

Singleton {
    id: root

    property var items: []                    // [{ id, label, at: ms }], soonest first
    readonly property var next: items.length ? items[0] : null
    property var ringing: null                // the alarm ringing now
    property real ringStartedAt: 0
    property bool canWake: false              // kuwai-wake installed (the file is ours to write)

    // "7:30", "6am", "18:05 tea" → { at, label } (the next time it comes round).
    function parse(input) {
        const m = /^(?:alarm\s+)?(?:at\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\b\s*(.*)$/i.exec(String(input || "").trim());
        if (!m) return null;
        let h = +m[1], min = +(m[2] || 0);
        const ap = (m[3] || "").toLowerCase();
        if (h > 23 || min > 59 || (ap && (h < 1 || h > 12))) return null;
        if (ap === "pm" && h < 12) h += 12;
        if (ap === "am" && h === 12) h = 0;
        const d = new Date();
        d.setHours(h, min, 0, 0);
        if (d <= new Date()) d.setDate(d.getDate() + 1);
        return { at: d.getTime(), label: m[4].trim() || "Alarm" };
    }
    function add(input) {
        const a = parse(input);
        if (!a) return null;
        items = [...items, { id: Date.now(), label: a.label, at: a.at }].sort((x, y) => x.at - y.at);
        save();
        return a;
    }
    function cancel(id) { items = items.filter(i => i.id !== id); save(); }

    // ── Ringing ──────────────────────────────────────────────────────────
    function ring(a) {
        ringing = a;
        ringStartedAt = Date.now();
        // The island grows the alarm (AlarmCard): Snooze and Stop, until answered.
        // Locked, the lock island has the same two (LockIsland).
        Moments.showCard({ key: "alarm", kind: "alarm", sticky: true, id: a.id, title: a.label,
                           sub: Dates.time(a.at) + " · Alarm",
                           act: { secondary: ["Snooze", () => root.snooze(9)], primary: ["Stop", () => root.stop()] } }, 5 * 60000);
    }
    // The card folded some other way (Escape, a click away): that's Stop too,
    // so it never rings with nothing on screen to answer.
    Connections {
        target: Moments
        function onCardChanged() { if (root.ringing && !(Moments.card && Moments.card.key === "alarm")) root.stop(); }
    }
    function stop() {
        const a = ringing;
        ringing = null;
        if (a) { items = items.filter(i => i.id !== a.id); save(); }
        if (Moments.card && Moments.card.key === "alarm") Moments.dropCard();
    }
    function snooze(mins) {
        if (!ringing) return;
        const a = ringing;
        ringing = null;
        if (Moments.card && Moments.card.key === "alarm") Moments.dropCard();
        items = [...items.filter(i => i.id !== a.id), { id: Date.now(), label: a.label, at: Date.now() + mins * 60000 }].sort((x, y) => x.at - y.at);
        save();
    }
    // The sound, again and again while it rings (5 minutes at most).
    Timer {
        interval: 2600; repeat: true; triggeredOnStart: true
        running: root.ringing !== null
        onTriggered: {
            if (Date.now() - root.ringStartedAt > 5 * 60000) {
                // Unanswered for 5 minutes: quiet, and said in the center.
                missed.createObject(root, { alarm: root.ringing });
                root.stop();
                return;
            }
            bell.running = true;
        }
    }
    Process { id: bell; command: ["pw-play", "--volume", "1.0", "/usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga"] }
    Component {
        id: missed
        Process {
            property var alarm
            running: true
            command: [Paths.bin + "/kuwai-notify", "-a", "Alarm", "-i", "alarm-symbolic", "Alarm went unanswered", alarm.label + " · " + Dates.time(alarm.at)]
            onExited: destroy()
        }
    }
    Timer {
        interval: 5000; repeat: true; triggeredOnStart: true
        running: root.items.length > 0
        onTriggered: {
            const now = Date.now();
            // Missed by more than an hour (the laptop was off): say so, don't ring.
            const stale = root.items.filter(i => now - i.at >= 3600000 && !(root.ringing && root.ringing.id === i.id));
            if (stale.length) {
                for (const a of stale)
                    Quickshell.execDetached([Paths.bin + "/kuwai-notify", "-a", "Alarm", "-i", "alarm-symbolic", "Missed alarm", a.label + " · " + Dates.time(a.at)]);
                root.items = root.items.filter(i => stale.indexOf(i) < 0);
                root.save();
            }
            if (root.ringing) return;
            const due = root.items.find(i => i.at <= now);
            if (due) root.ring(due);
        }
    }

    // ── Kept, and the wake time for the RTC ──────────────────────────────
    readonly property string file: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/kuwai-data/alarms.json"
    // kuwai-wake once system/install has been run again after the rename;
    // until then the installed rice-wake (same helper, its old name).
    readonly property var wakeFiles: ["/var/lib/kuwai-wake/at", "/var/lib/rice-wake/at"]
    property bool loaded: false
    Process { id: backupBad; command: ["cp", "-f", root.file, root.file + ".bad"] }
    FileView {
        id: store
        path: root.file
        printErrors: false
        onLoaded: {
            const raw = text().trim();
            if (raw) {
                try {
                    const parsed = JSON.parse(raw);
                    if (Array.isArray(parsed)) root.items = parsed.sort((a, b) => a.at - b.at);
                    else backupBad.running = true;
                } catch (e) { backupBad.running = true; }
            }
            root.loaded = true;
            root.armWake();
        }
        onLoadFailed: { root.loaded = true; root.armWake(); }
    }
    function save() {
        if (!loaded) return;
        mk.running = true;
        armWake();
    }
    Process { id: mk; command: ["mkdir", "-p", root.file.replace(/\/[^/]*$/, "")]; onExited: store.setText(JSON.stringify(root.items)) }
    // One number: the next alarm a minute early (time to resume), or 0.
    property bool wakePending: false
    function armWake() {
        if (wake.running) { wakePending = true; return; }
        wakePending = false;
        const t = next ? Math.floor(next.at / 1000) - 60 : 0;
        wake.command = ["sh", "-c", 'for f in "$2" "$3"; do [ -w "$f" ] && { printf %s "$1" > "$f"; exit 0; }; done; exit 3', "sh",
                        String(t > Date.now() / 1000 + 30 ? t : 0), wakeFiles[0], wakeFiles[1]];
        wake.running = true;
    }
    Process { id: wake; onExited: code => { root.canWake = code === 0; if (root.wakePending) root.armWake(); } }

    IpcHandler {
        target: "alarm"
        function add(text: string): string { const a = root.add(text); return a ? a.label + " · " + Dates.weekdayTime(a.at) + (root.canWake ? "" : " (install system/install to wake from sleep)") : "can't read a time in: " + text; }
        function list(): string { return JSON.stringify(root.items); }
        function clear(): void { root.items = []; root.save(); }
        function stop(): void { root.stop(); }
        function snooze(): void { root.snooze(9); }
    }
}
