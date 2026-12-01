pragma Singleton

// Reminders, said the way you'd say them (the launcher, `kuwai remind …`):
//   "remind me at 5 to call mum"        today 17:00 (or 05:00 if it's before 5 am now)
//   "in 20m stretch" · "in 1h30m tea"    from now
//   "at 17:30 standup" · "5pm review"    today, or tomorrow if that time has passed
//   "tomorrow 9am dentist"               tomorrow
// Kept in ~/.local/share/kuwai-data/reminders.json (across restarts and sleep: a
// reminder due while asleep fires on waking). When one is due: a moment in
// the island and a notification you can snooze from the center.
// (No braces before the pragma: Quickshell's scanner stops at the first.)

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

Singleton {
    id: root

    property var items: []                    // [{ id, text, at: ms }], soonest first
    readonly property var next: items.length ? items[0] : null

    // ── Words → { at, text } or null ─────────────────────────────────────
    function parse(input) {
        let s = String(input || "").trim().replace(/^remind( me)?\s*/i, "").replace(/\s+/g, " ");
        if (!s) return null;
        const now = new Date();
        let at = null, rest = s;
        // in 20m / in 1h30m / in 2 hours
        let m = /^in\s+((?:\d+(?:\.\d+)?\s*(?:h|hr|hrs|hours?|m|min|mins|minutes?|s|sec|secs|seconds?)\s*)+)\s*(?:to\s+)?(.*)$/i.exec(s);
        if (m) {
            const secs = Timers.parse(m[1]);
            if (secs > 0) { at = new Date(now.getTime() + secs * 1000); rest = m[2]; }
        }
        if (!at) {
            // [tomorrow] [at] 5 / 5pm / 17:30 / 5:30 pm [to] text
            m = /^(tomorrow\s+)?(?:at\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\b\s*(?:tomorrow\s*)?(?:to\s+)?(.*)$/i.exec(s);
            if (m) {
                const tomorrow = !!m[1] || /\btomorrow\b/i.test(s.slice(0, s.length - m[5].length));
                let h = +m[2], min = +(m[3] || 0);
                const ap = (m[4] || "").toLowerCase();
                if (h > 23 || min > 59 || (ap && (h < 1 || h > 12))) return null;
                if (ap === "pm" && h < 12) h += 12;
                if (ap === "am" && h === 12) h = 0;
                const d = new Date(now);
                d.setSeconds(0, 0);
                if (tomorrow) d.setDate(d.getDate() + 1);
                d.setHours(h, min);
                // "at 5" with no am/pm: the next 5 o'clock that's ahead.
                if (!ap && !tomorrow && h < 12 && d <= now) { d.setHours(h + 12); }
                if (!ap && !tomorrow && h < 12 && d <= now) { d.setDate(d.getDate() + 1); d.setHours(h, min); }
                else if (!tomorrow && d <= now) d.setDate(d.getDate() + 1);
                at = d; rest = m[5];
            }
        }
        if (!at) return null;
        rest = rest.replace(/^to\s+/i, "").trim();
        return { at: at.getTime(), text: rest || "Reminder" };
    }
    function when(ms) {
        const d = new Date(ms), now = new Date();
        const same = d.toDateString() === now.toDateString();
        const tmr = new Date(now); tmr.setDate(now.getDate() + 1);
        const day = same ? "today" : d.toDateString() === tmr.toDateString() ? "tomorrow" : Dates.shortDate(d);
        return day + " at " + Dates.time(d);
    }
    function add(input) {
        const r = parse(input);
        if (!r) return null;
        items = [...items, { id: Date.now() * 100 + items.length % 100, text: r.text, at: r.at }].sort((a, b) => a.at - b.at);
        save();
        return r;
    }
    function cancel(id) { items = items.filter(i => i.id !== id); save(); }
    function settle(id) {
        const nextFired = Object.assign({}, firedIds);
        delete nextFired[id];
        firedIds = nextFired;
        items = items.filter(i => i.id !== id);
        save();
    }
    function snooze(r, mins) {
        const nextFired = Object.assign({}, firedIds);
        delete nextFired[r.id];
        firedIds = nextFired;
        items = [...items.filter(i => i.id !== r.id), { id: Date.now() * 100 + items.length % 100, text: r.text, at: Date.now() + mins * 60000 }].sort((a, b) => a.at - b.at);
        save();
    }

    // The notification, with Snooze (10 min) and Done; it waits for the
    // answer (kuwai-notify -w prints the action's key) and then goes.
    Component {
        id: asker
        Process {
            property var reminder
            running: true
            command: [Paths.bin + "/kuwai-notify", "-w", "-a", "Reminders", "-i", "appointment-soon",
                      "-A", "snooze=Snooze 10 min", "-A", "done=Done", "Reminder", reminder.text]
            stdout: StdioCollector { id: said }
            onExited: code => {
                if (!root.items.some(i => i.id === reminder.id)) { destroy(); return; }
                const ans = said.text.trim();
                if (ans === "snooze") root.snooze(reminder, 10);
                else if (ans === "done" || code === 0) root.settle(reminder.id);
                destroy();
            }
        }
    }

    // ── Due: the island first, the center if it went unanswered ──────────
    // A card grows out of the island (AlarmCard) with Later and Done, for
    // 30 s (held while the pointer is on it). Unanswered, it goes to the
    // notification center, still with Snooze and Done: one place at a time.
    property var asking: null
    property var firedIds: ({})
    function present(r) {
        if (asking) asker.createObject(root, { reminder: asking });   // two at once: the first goes to the center
        asking = r;
        const late = Date.now() - r.at > 120000;
        const shown = Moments.showCard({ key: "reminder", kind: "reminder", sticky: true, id: r.id, title: r.text,
                           sub: late ? "Reminder · due " + Dates.time(r.at) : "Reminder · now",
                           act: { secondary: ["Later", () => { root.asking = null; root.snooze(r, 10); }],
                                  primary: ["Done", () => { root.asking = null; root.settle(r.id); }] } }, 30000);
        if (!shown) {
            asking = null;
            asker.createObject(root, { reminder: r });
        }
        chime.running = true;
    }
    Connections {
        target: Moments
        function onCardChanged() {
            if (root.asking && !(Moments.card && Moments.card.key === "reminder" && Moments.card.id === root.asking.id)) {
                asker.createObject(root, { reminder: root.asking });
                root.asking = null;
            }
        }
    }
    Process { id: chime; command: ["pw-play", "--volume", "0.7", "/usr/share/sounds/freedesktop/stereo/bell.oga"] }

    // ── Due ──────────────────────────────────────────────────────────────
    signal due(var r)
    Timer {
        interval: 15000; repeat: true; triggeredOnStart: true
        running: root.items.length > 0
        onTriggered: {
            const now = Date.now();
            const done = root.items.filter(i => i.at <= now && !root.firedIds[i.id]);
            if (!done.length) return;
            const nextFired = Object.assign({}, root.firedIds);
            for (const r of done) nextFired[r.id] = true;
            root.firedIds = nextFired;
            for (const r of done) { root.due(r); root.present(r); }
        }
    }

    // ── Kept ─────────────────────────────────────────────────────────────
    readonly property string file: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/kuwai-data/reminders.json"
    property bool loaded: false
    Process { id: backupBad; command: ["cp", "-f", root.file, root.file + ".bad"] }
    FileView {
        id: store
        atomicWrites: true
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
        }
        onLoadFailed: root.loaded = true
    }
    function save() {
        if (!loaded) return;
        mk.running = true;
    }
    Process { id: mk; command: ["mkdir", "-p", root.file.replace(/\/[^/]*$/, "")]; onExited: store.setText(JSON.stringify(root.items)) }

    IpcHandler {
        target: "remind"
        function add(text: string): string { const r = root.add(text); return r ? r.text + " · " + root.when(r.at) : "can't read a time in: " + text; }
        function list(): string { return JSON.stringify(root.items); }
        function clear(): void { root.items = []; root.save(); }
    }
}
