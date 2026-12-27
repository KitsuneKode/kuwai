pragma Singleton

// Your calendars' events, for the calendar panel and the island's "in 10 min"
// moment. ~/.config/kuwai/calendars.txt, one per line: an iCal link over HTTPS
// (Google's "Secret address in iCal format", Outlook, iCloud…), keyring:NAME
// (secret-tool service kuwai-calendar name NAME), or a .ics path; # comments.
// Fetched every 30 minutes into ~/.cache/kuwai/calendars/ (only the link
// itself is requested; nothing else leaves the machine).
//
// Parsing is the small useful part of iCalendar: VEVENTs with DTSTART/DTEND
// (dates, local times, UTC "Z" times; a TZID is read as local time), SUMMARY,
// LOCATION, and RRULE FREQ=DAILY/WEEKLY/MONTHLY/YEARLY with INTERVAL, COUNT,
// UNTIL and BYDAY (weekly), minus EXDATEs, expanded from yesterday to 60 days.
// (No braces before the pragma: Quickshell's scanner stops at the first.)

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "meeting.mjs" as MeetingLogic
import "calendarSync.mjs" as Sync

Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME") || ""
    readonly property string listPath: (Quickshell.env("XDG_CONFIG_HOME") || home + "/.config") + "/kuwai/calendars.txt"
    readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME") || home + "/.cache") + "/kuwai/calendars"

    property var events: []          // [{ start: ms, end: ms, title, location, allDay, private }], sorted
    property bool configured: false
    property bool read: false
    property var accounts: []
    readonly property var troubled: Sync.troubled(accounts)
    readonly property bool blind: Sync.blind(accounts)
    readonly property bool syncing: fetch.running
    function retry() { refresh(); }

    // ── Sources ──────────────────────────────────────────────────────────
    FileView {
        id: list
        path: root.listPath
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.refresh()
        onLoadFailed: { root.configured = false; root.events = []; root.accounts = []; }
    }
    readonly property var sources: (list.loaded ? list.text() : "").split("\n").map(l => l.trim()).filter(l => l && !l.startsWith("#"))

    // Fetch the links, then read every calendar (fetched and local) as one
    // stream with a marker between files.
    function refresh() {
        configured = sources.length > 0;
        if (!configured) { events = []; accounts = []; return; }
        if (!fetch.running) fetch.running = true;
    }
    Process {
        id: fetch
        // The list is read here, never passed: a secret link stays out of argv.
        command: ["sh", "-c", `
            umask 077; dir=$1; list=$2; mkdir -p "$dir"; chmod 700 "$dir"; chmod 600 "$dir"/*.ics 2>/dev/null; i=0
            while IFS= read -r src || [ -n "$src" ]; do
                src=$(printf %s "$src" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
                case $src in ""|"#"*) continue ;; esac
                i=$((i + 1))
                state=ok
                label=$(printf %s "$src" | sed 's|^[a-z]*://||; s|[/?#].*||; s|.*@||')
                case $src in keyring:*)
                    name=\${src#keyring:}
                    case $name in ""|*[!A-Za-z0-9_-]*) continue ;; esac
                    label=$name
                    src=$(secret-tool lookup service kuwai-calendar name "$name" 2>/dev/null) || { printf 'X-KUWAI-SYNC:%s:keyring:%s\\n' "$i" "$label"; continue; } ;;
                esac
                f=
                case $src in
                    https://*|webcal://*)
                        url=$(printf %s "$src" | sed 's#^webcal://#https://#')
                        printf %s "$url" | grep -q '[[:space:]"\\\\]' && { printf 'X-KUWAI-SYNC:%s:failed:%s\\n' "$i" "$label"; continue; }
                        printf 'url = "%s"\\n' "$url" | curl -sfL --max-time 15 --max-filesize 8M --proto =https --proto-redir =https -K - -o "$dir/$i.ics.tmp" \\
                            && mv -f "$dir/$i.ics.tmp" "$dir/$i.ics" \\
                            || { rm -f "$dir/$i.ics.tmp"; state=failed; [ -s "$dir/$i.ics" ] && state=stale; }
                        f="$dir/$i.ics" ;;
                    http://*) printf 'X-KUWAI-SYNC:%s:insecure:%s\\n' "$i" "$label"; continue ;;
                    "~/"*) f="$HOME/\${src#\\~/}"; label=\${f##*/} ;;
                    *) f=$src; label=\${f##*/} ;;
                esac
                [ -r "$f" ] || { [ "$state" = ok ] && state=missing; printf 'X-KUWAI-SYNC:%s:%s:%s\\n' "$i" "$state" "$label"; continue; }
                printf 'X-KUWAI-SYNC:%s:%s:%s\\n' "$i" "$state" "$label"
                if out=$(python3 -I "$3" < "$f" 2>/dev/null); then printf '%s\\n' "$out"; else cat "$f"; fi
                printf '\\nX-RICE-END-OF-FILE\\n'
            done < "$list"`, "sh", root.cacheDir, root.listPath, Paths.bin + "/kuwai-ics-utc"]
        stdout: StdioCollector { onStreamFinished: { root.events = root.parse(text); root.accounts = Sync.syncOf(text); root.read = true; root.fetchedAt = Date.now(); } }
    }
    property real fetchedAt: 0
    readonly property bool away: Saver.sessionAway
    onAwayChanged: if (!away && configured && (!read || Date.now() - fetchedAt >= 30 * 60 * 1000)) refresh()
    Timer { interval: 30 * 60 * 1000; running: root.configured && !root.away; repeat: true; onTriggered: root.refresh() }

    // ── iCalendar, the useful part ───────────────────────────────────────
    function parseTime(v, params) {
        // 20261104 (a date) · 20261104T093000 (local) · 20261104T093000Z (UTC)
        const m = /^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})?(Z)?)?$/.exec(v || "");
        if (!m) return null;
        const [y, mo, d, h, mi, s, z] = [m[1], m[2], m[3], m[4], m[5], m[6], m[7]];
        if (h === undefined) return { ms: new Date(+y, +mo - 1, +d).getTime(), allDay: true };
        if (z) return { ms: Date.UTC(+y, +mo - 1, +d, +h, +mi, +(s || 0)), allDay: false };
        return { ms: new Date(+y, +mo - 1, +d, +h, +mi, +(s || 0)).getTime(), allDay: false };
    }
    function icsText(t) { return String(t || "").replace(/\\n/gi, " ").replace(/\\([,;\\])/g, "$1").trim(); }

    function parse(text) {
        // Unfold continuation lines (a line starting with a space continues the last).
        const lines = text.replace(/\r\n/g, "\n").replace(/\n[ \t]/g, "").split("\n");
        const from = Date.now() - 86400000, to = Date.now() + 60 * 86400000;
        const out = [];
        let ev = null;
        const series = new Map(), replacements = new Map();
        function collect(e) {
            if ("original" in e && (!e.uid || !e.original)) return;
            if (!e.original) {
                if (!e.start && !e.cancelled) return;
                const id = e.uid || e;
                const master = series.get(id);
                if (!master || e.sequence >= master.sequence) series.set(id, e);
                return;
            }
            if (!e.cancelled && !e.start) return;
            if (!replacements.has(e.uid)) replacements.set(e.uid, new Map());
            const byTime = replacements.get(e.uid);
            const old = byTime.get(e.original.ms);
            if (!old || e.sequence >= old.sequence) byTime.set(e.original.ms, e);
        }
        function finishFeed() {
            for (const e of series.values()) {
                const changes = replacements.get(e.uid);
                if (changes) {
                    for (const change of changes.values()) {
                        if (e.private) change.private = true;
                        if (e.cancelled && e.sequence >= change.sequence) change.cancelled = true;
                        if (change.future && change.cancelled) e.stop = Math.min(e.stop || Infinity, change.original.ms);
                    }
                }
                expand(e, from, to, out, changes);
            }
            for (const changes of replacements.values()) {
                for (const e of changes.values()) expand(e, from, to, out, null);
            }
            series.clear();
            replacements.clear();
        }
        for (const raw of lines) {
            if (raw === "X-RICE-END-OF-FILE" || raw === "END:VCALENDAR") { finishFeed(); ev = null; continue; }
            if (raw === "BEGIN:VEVENT") { ev = { exdates: [], sequence: 0 }; continue; }
            if (raw === "END:VEVENT") { if (ev) collect(ev); ev = null; continue; }
            if (!ev) continue;
            const c = raw.indexOf(":");
            if (c < 0) continue;
            const head = raw.slice(0, c), value = raw.slice(c + 1);
            const name = head.split(";")[0].toUpperCase();
            if (name === "UID") ev.uid = value.trim();
            else if (name === "RECURRENCE-ID") {
                ev.original = parseTime(value);
                ev.future = /;RANGE=THISANDFUTURE(?:;|$)/i.test(head);
            }
            else if (name === "SEQUENCE" && Number.isInteger(+value) && +value >= 0) ev.sequence = +value;
            else if (name === "SUMMARY") ev.title = icsText(value);
            else if (name === "LOCATION") ev.location = icsText(value);
            else if (name === "URL" || name === "DESCRIPTION" || name === "X-GOOGLE-CONFERENCE" || name === "X-MICROSOFT-SKYPETEAMSMEETINGURL") ev.links = (ev.links || "") + " " + value.replace(/\\n/gi, " ");
            else if (name === "DTSTART") ev.start = parseTime(value);
            else if (name === "DTEND") ev.end = parseTime(value);
            else if (name === "RRULE") ev.rrule = value;
            else if (name === "EXDATE") for (const x of value.split(",")) { const t = parseTime(x); if (t) ev.exdates.push(t.ms); }
            else if (name === "STATUS") ev.cancelled = value.toUpperCase() === "CANCELLED";
            else if (name === "CLASS") ev.private = value.toUpperCase() !== "PUBLIC";
        }
        finishFeed();
        out.sort((a, b) => a.start - b.start);
        return out;

        function expand(e, lo, hi, into, changes) {
            if (!e.start || e.cancelled) return;
            const dur = e.end ? Math.max(0, e.end.ms - e.start.ms) : (e.start.allDay ? 86400000 : 3600000);
            const call = MeetingLogic.callLink([e.location, e.links, e.title].join(" "));
            const push = s => {
                if (s + dur < lo || s > hi || s >= e.stop || e.exdates.indexOf(s) >= 0 || (changes && changes.has(s))) return;
                into.push({ start: s, end: s + dur, title: e.title || "(No title)", location: e.location || "", allDay: e.start.allDay, private: !!e.private, call: call });
            };
            if (!e.rrule) { push(e.start.ms); return; }
            const r = {};
            for (const kv of e.rrule.split(";")) { const [k, v] = kv.split("="); r[k.toUpperCase()] = v; }
            const freq = r.FREQ, step = Math.max(1, +(r.INTERVAL || 1));
            const until = r.UNTIL ? (parseTime(r.UNTIL) || { ms: hi }).ms : hi;
            let count = r.COUNT ? +r.COUNT : Infinity;
            const days = r.BYDAY ? r.BYDAY.split(",").map(d => ["SU", "MO", "TU", "WE", "TH", "FR", "SA"].indexOf(d.slice(-2))) : null;
            const base = new Date(e.start.ms);
            let kStart = 0;
            const floor = lo - dur;
            if (e.start.ms < floor) {
                const loDate = new Date(floor);
                if (freq === "DAILY") {
                    const skip = Math.max(0, Math.floor((floor - e.start.ms) / (86400000 * step)) - 1);
                    if (count === Infinity) kStart = skip;
                    else if (skip > 0) { if (skip >= count) return; count -= skip; kStart = skip; }
                } else if (freq === "WEEKLY" && count === Infinity) {
                    kStart = Math.max(0, Math.floor((floor - e.start.ms) / (7 * 86400000 * step)) - 1);
                } else if (freq === "MONTHLY" && count === Infinity) {
                    kStart = Math.max(0, Math.floor(((loDate.getFullYear() - base.getFullYear()) * 12 + (loDate.getMonth() - base.getMonth())) / step) - 2);
                } else if (freq === "YEARLY" && count === Infinity) {
                    kStart = Math.max(0, Math.floor((loDate.getFullYear() - base.getFullYear()) / step) - 1);
                }
            }
            for (let k = kStart, guard = 0; guard < 2000 && count > 0; k++, guard++) {
                const d = new Date(base);
                if (freq === "DAILY") d.setDate(base.getDate() + k * step);
                else if (freq === "WEEKLY") d.setDate(base.getDate() + k * 7 * step);
                else if (freq === "MONTHLY") d.setMonth(base.getMonth() + k * step);
                else if (freq === "YEARLY") d.setFullYear(base.getFullYear() + k * step);
                else { push(e.start.ms); return; }
                if (d.getTime() > until || d.getTime() > hi) return;
                if (freq === "WEEKLY" && days && days.length) {
                    // Each listed weekday of this week (week starting on the base's weekday).
                    for (let w = 0; w < 7 && count > 0; w++) {
                        const x = new Date(d); x.setDate(d.getDate() + w);
                        if (days.indexOf(x.getDay()) < 0 || x.getTime() < e.start.ms || x.getTime() > until) continue;
                        count--; push(x.getTime());
                    }
                } else { count--; push(d.getTime()); }
            }
        }
    }

    // The events of a day (any that overlap it).
    function eventsOn(day) {
        const a = new Date(day.getFullYear(), day.getMonth(), day.getDate()).getTime(), b = a + 86400000;
        return events.filter(e => e.start < b && e.end > a);
    }
    function nextAfter(now, within) {
        return events.find(e => !e.allDay && e.start > now && e.start - now <= within) || null;
    }
    function nextToday(now, within) {
        const midnight = new Date(now);
        midnight.setHours(24, 0, 0, 0);
        return events.find(e => !e.allDay && e.start > now && e.start - now <= within && e.start < midnight.getTime()) || null;
    }
    function timeOf(e) {
        if (e.allDay) return "All day";
        return Dates.time(e.start) + " – " + Dates.time(e.end);
    }
}
