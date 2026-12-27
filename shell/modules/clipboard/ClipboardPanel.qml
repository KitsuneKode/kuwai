// The clipboard island: kuwai's dynamic island, at the top centre under
// the bar, doing its first job.
//
//   copy anything →      ╭──────────────────────────────╮
//                        │ ▣  Copied   npm run dev       │   (1.9s, then gone)
//                        ╰──────────────────────────────╯
//   Super+V → the pill melts down into a shelf of cards:
//   ╭──────────────────────────────────────────────────────────────╮
//   │ ⌕ [Images ×] search…                              All types ⌄ │
//   │ T ┌──────┐┌──────┐┌──────┐  Y ┌──────┐┌──────┐                │
//   │ O │ img  ││ </>  ││ ████ │  E │ x.com││ text │  …             │
//   │ D └──────┘└──────┘└──────┘  S └──────┘└──────┘                │
//   │ npm run dev                  Code · Bash · 11 characters      │
//   │ ⎘ Paste to Kitty ↵   Look Space                   Actions ⌃K  │
//   ╰──────────────────────────────────────────────────────────────╯
//
// One surface morphs between the two: width and radius on the moderate
// spring, height a touch ahead of width; the pill's words fade out early, the
// shelf fades in late. Interruptible both ways. Reduce Motion: it just appears.
// Keys move the choice at once: no glide, no scale, the shelf scrolls to it.
//
// ↵ pastes the newest copy into the window you came from: it is chosen on open
// and stays chosen as the list refreshes (ClipState.pick) until you move.
// ↑↓ always move; ←→ edit a search · ⇧↵ copy · ⌃↵ open · Space/⌃Y Quick Look ·
// ⌃K every action · ⌃E edit then paste · ⌃P pin · ⌃O text from an image ·
// ⌃S save image · ⇧⌦/⌃X delete (⌃Z brings it back for a few seconds) ·
// ⌃H show secret · ⌃R raw/rendered (Quick Look) · ⌃⇥ filter · ⌥1–9 paste the
// nth (hold ⌥ to see) · ⌃⇧⌫ twice clears history (no undo) · F1, ⌃/ or ?
// every key.
//
// What's over the shelf is one `mode` (services/clipstate.mjs, tested in
// tests/shell/clipstate.test.mjs): browse, quicklook (→ edit), naming,
// actions, filter, date, keys, confirmWipe. Every overlay reads its `open`
// from it, so at most one shows; opening one closes the one before. Esc
// steps back one level: edit → Quick Look → the shelf, any other overlay →
// the shelf; on the shelf it clears the marks, the search, the type filter,
// the date, then closes the panel.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
// Quickshell reloads on QML changes, not on the JS modules they import: after
// changing clipstate.mjs, save this file too (or restart).
import "../../services/clipstate.mjs" as ClipState
import "../../services/keynav.mjs" as Nav
import "../../services/readline.mjs" as Readline
import "../../services/surfaceState.mjs" as Surface
import "../../services/keyProbe.mjs" as KeyProbe

Scope {
    id: root

    readonly property bool open: Clipboard.open
    property string query: ""
    property string filter: "all"
    readonly property bool dictation: filter === "dictation"
    readonly property bool shots: filter === "shots"
    readonly property bool historyLoaded: dictation ? Clipboard.dictationState !== "loading" : shots ? Clipboard.shotState !== "loading" : Clipboard.loaded
    onDictationChanged: {
        clearMarks();
        if (open && dictation) Clipboard.refreshDictation();
    }
    onShotsChanged: {
        clearMarks();
        if (open && shots) Clipboard.refreshShots();
    }
    property string selKey: ""
    property bool revealed: false
    property var surfaceState: Surface.createSurfaceState()
    readonly property var surfaceOut: Surface.surfaceOutputs(surfaceState)
    readonly property bool armed: surfaceOut.armed
    function dispatchSurface(ev) {
        const res = Surface.stepSurface(root.surfaceState, ev);
        root.surfaceState = res.state;
        for (let i = 0; i < res.effects.length; i++) {
            const eff = res.effects[i];
            if (eff.type === "scheduleBegin") {
                dispatchSurface({ type: "surfaceMapped", seq: eff.seq });
            } else if (eff.type === "scheduleArm") {
                armTimer.seq = eff.seq;
                armTimer.restart();
            } else if (eff.type === "startClose") {
                armTimer.stop();
                dispatchSurface({ type: "foldDone", seq: eff.seq });
            } else if (eff.type === "requestClose") {
                Clipboard.open = false;
                Clipboard.recordSetup = false;
            }
        }
    }
    property bool altHeld: false
    property Item selRow: null
    property Item searchField: null
    property Item listView: null
    property Item actionMenu: null
    property Item filterMenu: null
    property Item quickLook: null
    property Item typeButton: null
    property Item actionsButton: null
    property Item tips: null
    property Item keySheet: null
    property Item datePicker: null
    property Item dateButton: null

    // ── When: a date range from the calendar, or @today / @yesterday / @7d /
    // @month typed in the search (the token wins while it's there) ─────────
    property real dateFrom: 0
    property real dateTo: 0
    property string dateLabel: ""
    function setDate(from, to, label) { dateFrom = from; dateTo = to; dateLabel = label; }
    readonly property var typedDate: {
        const m = query.match(/(^|\s)@(today|yesterday|7d|week|month)\b/i);
        if (!m) return null;
        const day = 86400000, now = new Date(), today = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
        const w = m[2].toLowerCase();
        return w === "today" ? { from: today, to: today + day, label: "Today" }
             : w === "yesterday" ? { from: today - day, to: today, label: "Yesterday" }
             : w === "month" ? { from: new Date(now.getFullYear(), now.getMonth(), 1).getTime(), to: today + day, label: "This month" }
             : { from: today - 6 * day, to: today + day, label: "Last 7 days" };
    }
    readonly property real fromMs: typedDate ? typedDate.from : dateFrom
    readonly property real toMs: typedDate ? typedDate.to : dateTo
    readonly property string whenLabel: typedDate ? typedDate.label : dateLabel
    function timeOf(e) { return e.shot ? (e.mtime || 0) : e.dictation ? (Date.parse(e.ts) || 0) : e.pin !== "" ? (e.pinnedAt || 0) : (Clipboard.times[e.id] || 0); }
    function inDate(e) {
        if (!fromMs && !toMs) return true;
        const t = timeOf(e);
        return t > 0 && t >= fromMs && (!toMs || t < toMs);
    }
    readonly property var dayCounts: {
        if (!open || mode !== "date") return ({});
        const c = {};
        const add = t => { if (!t) return; const d = new Date(t); const k = d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0"); c[k] = (c[k] || 0) + 1; };
        for (const id in Clipboard.times) add(Clipboard.times[id]);
        for (const p of Clipboard.pins) add(p.pinnedAt);
        return c;
    }
    // ── What's over the shelf: one mode, one overlay at most ─────────────
    property string mode: "browse"
    readonly property real cardW: Theme.sp(184)
    readonly property real cardH: 186 + Theme.sp(40)
    readonly property real headH: Theme.sp(58)
    readonly property real footH: Theme.sp(48)
    readonly property var surf: ClipState.surfaces(mode)
    readonly property bool qlOpen: surf.quickLook
    readonly property bool naming: mode === "naming"
    readonly property bool confirmWipe: mode === "confirmWipe"
    function setMode(m) {
        if (!ClipState.isMode(m) || m === mode) return;
        const was = mode;
        mode = m;
        if (!ClipState.surfaces(m).quickLook) reading = false;
        if (was === "confirmWipe") { wipeWindow.stop(); if (status === wipeAsk) status = ""; }
        // Back to the search for anything that isn't a field of its own (an edit focuses its editor).
        if (m === "browse" || was === "edit" || was === "naming") focusSearch();
    }
    function toggleMode(m) { setMode(ClipState.toggle(mode, m)); }
    // A surface closed itself (a click outside, a pick, its own Esc).
    function leave(m) { setMode(ClipState.leave(mode, m)); }
    // Reading: Quick Look grows past the shelf into a large reading view.
    property bool reading: false
    onReadingChanged: if (reading && !qlOpen && !openQuickLook()) reading = false
    function tip(item, on, text, keys) { if (!tips) return; if (on) tips.show(item, text, keys); else tips.hide(item); }

    readonly property var filters: [
        { id: "all", label: "All types", glyph: "\u{f014c}" }, { id: "dictation", label: "Dictation", glyph: "\u{f036e}" },
        { id: "shots", label: "Screenshots", glyph: "\u{f0100}" },
        { id: "pinned", label: "Pinned", glyph: "\u{f0403}" },
        { id: "text", label: "Text", glyph: "\u{f09ed}" }, { id: "image", label: "Images", glyph: "\u{f02e9}" },
        { id: "files", label: "Files", glyph: "\u{f0214}" },
        { id: "link", label: "Links", glyph: "\u{f0339}" }, { id: "code", label: "Code", glyph: "\u{f0169}" },
        { id: "color", label: "Colors", glyph: "\u{f03d8}" }
    ]
    function filterLabel(id) { return (filters.find(f => f.id === id) || filters[0]).label; }

    // ── Results ──────────────────────────────────────────────────────────
    // @-filters typed into the search: @pin @image @text @file @link @code
    // @color @secret (any of them; with words: "@link github").
    readonly property var kindAliases: ({ pin: "pinned", pins: "pinned", pinned: "pinned", image: "image", images: "image", img: "image",
        text: "text", file: "files", files: "files", path: "files", link: "link", links: "link", url: "link",
        code: "code", color: "color", colour: "color", colors: "color", secret: "secret", secrets: "secret" })
    readonly property string atNames: {
        const out = [];
        const re = /(^|\s)@([a-z]+)\b/gi;
        let m;
        while ((m = re.exec(query)) !== null) { const k = kindAliases[m[2].toLowerCase()]; if (k && out.indexOf(k) < 0) out.push(k); }
        return out.join(" ");
    }
    readonly property var atKinds: atNames ? atNames.split(" ") : []
    readonly property var ts: Clipboard.terms(query.replace(/(^|\s)@(today|yesterday|7d|week|month)\b/gi, " ")
                                                  .replace(/(^|\s)@([a-z]+)\b/gi, (all, sp, w) => kindAliases[w.toLowerCase()] ? " " : all))
    function kindIs(e, k) {
        switch (k) {
        case "pinned": return Clipboard.isPinned(e);
        case "text": return ["text", "email"].includes(e.kind);
        case "files": return e.kind === "files" || e.kind === "path";
        case "secret": return !!e.secret;
        default: return e.kind === k;
        }
    }
    function searchText(e) {
        if (e.shot) return [e.title, e.ocr, e.name, e.hasSecret ? "has:secret secret" : ""].filter(x => x).join(" ");
        if (e.kind === "image") return "image " + e.ext + " " + e.dims;
        if (e.kind === "files") return "file " + decodeURIComponent(e.preview.replace(/file:\/\//g, " "));
        if (e.secret) return "secret key token";
        return e.preview;
    }
    function inFilter(e) {
        if (atKinds.length && !atKinds.some(k => kindIs(e, k))) return false;
        switch (filter) {
        case "pinned": return Clipboard.isPinned(e);
        case "text": return ["text", "email"].includes(e.kind);
        case "files": return e.kind === "files" || e.kind === "path";
        case "image": return e.kind === "image";
        case "link": return e.kind === "link";
        case "code": return e.kind === "code";
        case "color": return e.kind === "color";
        }
        return true;
    }
    // Your history in the order you copied it. A pinned item stays in its own
    // place (with its pin); the pins themselves (including ones whose copy has
    // left the history) show with @pin, the Pinned filter, or "Pinned first".
    readonly property bool showPins: filter === "pinned" || atKinds.indexOf("pinned") >= 0 || Settings.clipPinsFirst
    readonly property var rows: {
        if (!open && !warm) return [];
        const pinned = new Set(Clipboard.pins.map(p => p.source).filter(x => x));
        const pool = dictation ? Clipboard.dictationItems.map(e => ({ e: e, pin: false }))
            : shots ? Clipboard.shotItems.map(e => ({ e: e, pin: false }))
            : showPins
            ? [...Clipboard.pins.map(p => ({ e: p, pin: true })),
               ...Clipboard.items.filter(e => !pinned.has(e.id)).map(e => ({ e: e, pin: false }))]
            : Clipboard.items.map(e => ({ e: e, pin: false }));
        const hits = [];
        for (let i = 0; i < pool.length; i++) {
            const x = pool[i];
            if (!inFilter(x.e) || !inDate(x.e)) continue;
            const m = Clipboard.match(ts, searchText(x.e));
            if (m) hits.push({ key: x.pin ? "p:" + x.e.pin : "i:" + x.e.id, e: x.e, m: m, pin: x.pin, order: i });
        }
        if (ts.length) {
            // Best match first; recency breaks ties (and nudges near-ties).
            hits.sort((a, b) => (b.m.score - b.order * 0.02) - (a.m.score - a.order * 0.02));
            return hits;
        }
        // Browsing: by when it was copied; pins sit in their place with their
        // badge (Settings → Clipboard → "Pinned first" puts them on top).
        // (Already in copy order: the history is newest first, pins on top
        // only when they're asked for.)
        const when = h => h.pin ? (h.e.time || h.e.pinnedAt || 0) : timeOf(h.e);
        const out = [];
        let last = "";
        const day = 86400000, today = new Date().setHours(0, 0, 0, 0);
        for (const h of hits) {
            const t = when(h);
            let sec = h.pin ? "Pinned" : !t ? "Earlier" : t >= today ? "Today" : t >= today - day ? "Yesterday" : "Earlier";
            // Never back up a section (an item without a copy time mid-list).
            const rank = { Pinned: -1, Today: 0, Yesterday: 1, Earlier: 2 };
            if (last && rank[sec] < rank[last] && !(h.pin)) sec = last;
            if (sec !== last) { out.push({ key: "h:" + sec, header: sec }); last = sec; }
            out.push(h);
        }
        return out;
    }
    readonly property var entries: rows.filter(r => !r.header)
    readonly property bool anyFirst: ts.length > 0 || filter === "pinned" || atKinds.indexOf("pinned") >= 0
    readonly property var current: ClipState.pick(entries, selKey, anchorKey, anyFirst)
    readonly property string curKey: current ? current.key : ""
    readonly property var entry: current ? current.e : null
    property string anchorKey: ""
    function anchorAround(keys) {
        const gone = Object.create(null);
        for (const key of keys) gone[key] = true;
        let lo = -1, hi = -1;
        for (let i = 0; i < entries.length; i++) {
            if (!gone[entries[i].key]) continue;
            if (lo < 0) lo = i;
            hi = i;
        }
        if (lo < 0) { anchorKey = ""; return; }
        anchorKey = (entries[hi + 1] || entries[lo - 1] || { key: "" }).key;
        anchorExpiry.restart();
    }
    Timer { id: anchorExpiry; interval: 4000; onTriggered: root.anchorKey = "" }
    onRowsChanged: Qt.callLater(root.settleRows)
    function settleRows() {
        if (selKey && !entries.some(r => r.key === selKey)) {
            selKey = anchorKey && entries.some(r => r.key === anchorKey) ? anchorKey : "";
            anchorKey = "";
        }
        const keep = {};
        if (markedCount > 4) {
            for (const r of entries) if (marked[r.key]) keep[r.key] = true;
        } else {
            for (const k in marked) if (entries.some(r => r.key === k)) keep[k] = true;
        }
        if (Object.keys(keep).length !== markedCount) marked = keep;
        if (!listView) return;
        if (toStart) {
            toStart = false;
            listView.showStart();
        }
        listView.show(rows.findIndex(r => r.key === curKey));
    }

    // ── Several at once ──────────────────────────────────────────────────
    // ⌃-click marks a card, ⇧-click marks the run up to it, ⇧←/→ extends,
    // ⌃A marks everything shown; Esc clears. With cards marked, pin, delete,
    // copy and paste act on all of them (text joined by new lines).
    property var marked: ({})
    readonly property int markedCount: Object.keys(marked).length
    readonly property var markedEntries: entries.filter(r => marked[r.key])
    function mark(key, on) {
        if (dictation) return;
        const m = Object.assign({}, marked);
        if (on === undefined ? !m[key] : on) m[key] = true; else delete m[key];
        marked = m;
    }
    function markRange(toKey) {
        if (dictation) return;
        const a = entries.findIndex(r => r.key === curKey), b = entries.findIndex(r => r.key === toKey);
        if (a < 0 || b < 0) return;
        const m = Object.assign({}, marked);
        for (let i = Math.min(a, b); i <= Math.max(a, b); i++) m[entries[i].key] = true;
        marked = m;
        selKey = toKey;
    }
    function clearMarks() { marked = ({}); }
    function markAll() { if (dictation) return; const m = {}; for (const r of entries) m[r.key] = true; marked = m; }
    // Text of every marked card, in list order, joined by new lines.
    function joinedText(cb) {
        const list = markedEntries.map(r => r.e).filter(e => e.kind !== "image");
        const parts = new Array(list.length);
        let left = list.length;
        if (!left) { cb(""); return; }
        let next = 0;
        function readNext() {
            if (next >= list.length) return;
            const i = next++;
            withText(list[i], t => {
                parts[i] = t;
                if (--left === 0) cb(parts.join("\n"));
                else readNext();
            });
        }
        for (let i = 0; i < Math.min(4, list.length); i++) readNext();
    }
    function runMarked(id) {
        const rs = markedEntries;
        if (!rs.length) return false;
        switch (id) {
        case "pin": {
            const pinAll = rs.some(r => !Clipboard.isPinned(r.e));
            anchorAround(rs.map(r => r.key));
            for (const r of rs) if (Clipboard.isPinned(r.e) !== pinAll) Clipboard.togglePin(r.e);
            say((pinAll ? "Pinned " : "Unpinned ") + rs.length);
            break;
        }
        case "delete":
            anchorAround(rs.map(r => r.key));
            deleted(Clipboard.hold(rs.map(r => r.e)));
            break;
        case "copy": joinedText(t => { if (t) { Clipboard.run(["copy-text", "-"], t); say("Copied " + rs.length + " as one"); } }); break;
        case "paste": joinedText(t => { if (t) Clipboard.pasteText(t); }); break;
        default: return false;
        }
        clearMarks();
        return true;
    }
    onQueryChanged: first()
    onFilterChanged: first()
    onFromMsChanged: first()
    onDateToChanged: first()
    function retarget() { if (listView) listView.letGo(); Qt.callLater(root.settleRows); }
    property bool toStart: true
    function first() {
        if (listView) listView.letGo();
        clearMarks();
        selKey = "";
        anchorKey = "";
        toStart = true;
        Qt.callLater(root.settleRows);
    }
    property bool pointerSelecting: false
    function followPointer(key) {
        pointerSelecting = true;
        try { selKey = key; } finally { pointerSelecting = false; }
    }
    onCurKeyChanged: {
        revealed = false;
        if (!pointerSelecting) retarget();
    }
    property string lastKey: ""
    function backToLast() { if (lastKey && entries.some(r => r.key === lastKey)) selKey = lastKey; }
    function focusSearch() { if (searchField) searchField.forceActiveFocus(); }
    function select(key) { selKey = key; focusSearch(); }
    function move(step) {
        if (!entries.length) return;
        retarget();
        selKey = ClipState.stepKey(entries, curKey, step);
    }

    // ── Actions ──────────────────────────────────────────────────────────
    // The entry's full text: Quick Look may already have it; else fetch.
    function withText(e, fn) {
        if (quickLook && quickLook.entry === e && quickLook.full) fn(quickLook.full);
        else Clipboard.capture(["text", Clipboard.ref(e)], fn);
    }
    function isJson(t) { try { const v = JSON.parse(t); return typeof v === "object" && v !== null; } catch (e) { return false; } }
    function isB64(t) { return /^[A-Za-z0-9+/=\s]{16,}$/.test(t) && t.replace(/\s/g, "").length % 4 === 0; }
    function b64decode(t) {
        const chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        t = t.replace(/[^A-Za-z0-9+/]/g, "");
        let bits = 0, n = 0, bytes = [];
        for (const c of t) { n = (n << 6) | chars.indexOf(c); bits += 6; if (bits >= 8) { bits -= 8; bytes.push((n >> bits) & 255); } }
        try { return decodeURIComponent(bytes.map(b => "%" + b.toString(16).padStart(2, "0")).join("")); } catch (e) { return ""; }
    }
    readonly property var actionItems: {
        const e = entry;
        if (dictation) {
            const actions = [];
            if (e && e.hasClean) actions.push({ id: "paste", label: "Paste cleaned text", glyph: "\u{f0192}", keys: ["↵"] });
            if (e && e.hasRaw) actions.push({ id: "copy", label: "Paste raw text", glyph: "\u{f0192}", keys: ["Shift", "↵"] });
            if (e && e.secret) actions.push({ id: "reveal", label: revealed ? "Hide secret" : "Show secret", glyph: "\u{f0208}", keys: ["Ctrl", "H"] });
            if (!Clipboard.dictationBusy && e && e.retry) actions.push({ id: "retry", label: "Re-run cleanup locally", glyph: "\u{f00cf}" });
            if (!Clipboard.dictationBusy && e) actions.push({ id: "delete", label: "Delete dictation", glyph: "\u{f0a7a}", keys: ["Shift", "Del"], danger: true });
            if (!Clipboard.dictationBusy && Clipboard.dictationItems.length)
                actions.push({ id: "wipe", label: "Clear dictations", glyph: "\u{f0a7a}", keys: ["Ctrl", "Shift", "⌫"], danger: true });
            return actions;
        }
        if (shots) {
            if (!e) return [];
            const actions = [
                { id: "paste", label: "Annotate in Reaper", glyph: "\u{f03eb}", keys: ["↵"] },
                { id: "copy", label: "Copy image", glyph: "\u{f018f}", keys: ["Shift", "↵"] },
                { id: "ocr", label: "Detect text (OCR)", glyph: "\u{f05e7}", keys: ["Ctrl", "O"] },
                { id: "open", label: "Open file", glyph: "\u{f03cc}", keys: ["Ctrl", "↵"] }
            ];
            if (!Clipboard.shotBusy) actions.push({ id: "rename", label: "Smart rename", glyph: "\u{f0455}" });
            return actions;
        }
        if (!e) return [];
        const img = e.kind === "image", txt = !img && e.kind !== "file";
        const t = e.preview;
        const where = Clipboard.targetName();
        const a = [
            { id: "paste", label: where ? "Paste to " + where : "Paste", glyph: "\u{f0192}", keys: ["↵"], section: "Entry" },
            { id: "copy", label: "Copy to clipboard", glyph: "\u{f018f}", keys: ["Shift", "↵"], section: "Entry" },
            { id: "open", label: Clipboard.openLabel(e), glyph: "\u{f03cc}", keys: ["Ctrl", "↵"], section: "Entry" },
            { id: "quicklook", label: "Quick Look", glyph: "\u{f0208}", keys: ["Space"], section: "Entry" },
            { id: "read", label: "Read it large", glyph: "\u{f0293}", keys: ["Shift", "Space"], section: "Entry" },
            { id: "pin", label: Clipboard.isPinned(e) ? "Unpin" : "Pin", glyph: "\u{f0403}", keys: ["Ctrl", "P"], section: "Entry" }
        ];
        if (e.kind === "link" && !e.secret) a.push({ id: "bucket", label: "Save to bucket", icon: "bookmark", section: "Entry" });
        if (txt) a.push({ id: "edit", label: "Edit, then paste", glyph: "\u{f03eb}", keys: ["Ctrl", "E"], section: "Entry" });
        if (txt) a.push({ id: "nvim", label: "Edit in Neovim", glyph: "\u{f06e5}", keys: ["Ctrl", "Shift", "E"], section: "Entry" });
        if (img) {
            a.push({ id: "ocr", label: "Detect text (OCR)", glyph: "\u{f05e7}", keys: ["Ctrl", "O"], section: "Image" });
            a.push({ id: "save", label: "Save to Screenshots…", glyph: "\u{f0193}", keys: ["Ctrl", "S"], section: "Image" });
        }
        if (txt) {
            a.push({ id: "trim", label: "Paste trimmed, one line", glyph: "\u{f0a73}", section: "Paste as" });
            a.push({ id: "upper", label: "Paste as UPPERCASE", glyph: "\u{f0b34}", section: "Paste as" });
            a.push({ id: "lower", label: "Paste as lowercase", glyph: "\u{f0b33}", section: "Paste as" });
            if (t.trim().startsWith("{") || t.trim().startsWith("[")) a.push({ id: "json", label: "Paste formatted JSON", glyph: "\u{f0626}", section: "Paste as" });
            if (e.kind === "link") a.push({ id: "urldec", label: "Paste URL decoded", glyph: "\u{f0339}", section: "Paste as" });
            else a.push({ id: "urlenc", label: "Paste URL encoded", glyph: "\u{f0339}", section: "Paste as" });
            if (isB64(t)) a.push({ id: "b64", label: "Paste Base64 decoded", glyph: "\u{f0bb4}", section: "Paste as" });
        }
        if (e.secret) a.push({ id: "reveal", label: revealed ? "Hide secret" : "Show secret", glyph: "\u{f0208}", keys: ["Ctrl", "H"], section: "Entry" });
        a.push({ id: "delete", label: "Delete entry", glyph: "\u{f0a7a}", keys: ["Shift", "Del"], danger: true, section: "Manage" });
        if (Clipboard.items.some(x => x.secret)) a.push({ id: "secrets", label: "Forget everything that looks secret", glyph: "\u{f0306}", danger: true, section: "Manage" });
        a.push({ id: "wipe", label: "Clear history (pins stay)", glyph: "\u{f0a7a}", keys: ["Ctrl", "Shift", "⌫"], danger: true, section: "Manage" });
        return a;
    }
    // Quick Look's edit, kept (⌃S): copied as the newest entry (the original
    // stays in history), editing ends, Quick Look closes, and the shelf lands
    // on the new copy when the history reports it.
    property bool landOnNewest: false
    function keepEdited(t) {
        if (!t) return;
        setMode("browse");
        landOnNewest = true;
        Clipboard.run(["copy-text", "-"], t);
        say("Kept as a new copy");
        focusSearch();
    }
    Connections {
        target: Clipboard
        function onItemsChanged() { if (root.landOnNewest) { root.landOnNewest = false; root.first(); } }
    }
    function run(id) {
        if (dictation) { runDictation(id); return; }
        if (id === "ocr") {
            if (entry && entry.kind === "image" && (qlOpen || openQuickLook())) quickLook.detectText();
            return;
        }
        if (id === "bucket" && entry?.kind === "link" && !entry.secret) {
            Buckets.save({ op: "history", ref: Clipboard.ref(entry) });
            Clipboard.open = false;
            return;
        }
        if (id === "quicklook") { toggleQuickLook(); return; }
        if (shots) { runShot(id); return; }
        if (markedCount && runMarked(id)) return;
        const e = entry;
        if (!e && id !== "wipe") return;
        switch (id) {
        case "paste": Clipboard.paste(e); break;
        case "copy": Clipboard.copy(e); break;
        case "open": Clipboard.openWith(e); break;
        case "pin": say(Clipboard.isPinned(e) ? "Unpinned" : "Pinned"); anchorAround([curKey]); Clipboard.togglePin(e); break;
        case "read": reading = !reading; break;
        case "nvim": Clipboard.editIn(e); break;
        case "edit":
            if (e.kind === "image" || e.kind === "file") break;      // text only (the menu offers it for text only)
            if (e.secret) revealed = true;
            if (!qlOpen && !openQuickLook()) break;
            setMode("edit");
            break;
        case "reveal": revealed = !revealed; break;
        case "delete": anchorAround([curKey]); deleted(Clipboard.hold([e])); break;
        case "save":
            // Images get a name first (prefilled; Enter keeps it), then go to ~/Pictures/Screenshots.
            if (e.kind === "image") { setMode("naming"); nameField.text = "Screenshot_" + new Date().toISOString().replace(/[-:]/g, "").replace("T", "_").slice(0, 15); nameField.selectAll(); nameField.forceActiveFocus(); }
            else Clipboard.save(e, path => say(path ? "Saved " + path.replace(Quickshell.env("HOME"), "~") : "Couldn't save"));
            break;
        case "trim": withText(e, t => Clipboard.pasteText(t.replace(/\s+/g, " ").trim())); break;
        case "upper": withText(e, t => Clipboard.pasteText(t.toUpperCase())); break;
        case "lower": withText(e, t => Clipboard.pasteText(t.toLowerCase())); break;
        case "json": withText(e, t => { if (isJson(t)) Clipboard.pasteText(JSON.stringify(JSON.parse(t), null, 2)); else say("Not valid JSON"); }); break;
        case "urlenc": withText(e, t => Clipboard.pasteText(encodeURIComponent(t.trim()))); break;
        case "urldec": withText(e, t => { try { Clipboard.pasteText(decodeURIComponent(t.trim())); } catch (err) { say("Not a valid encoded URL"); } }); break;
        case "b64": withText(e, t => { const d = b64decode(t); if (d) Clipboard.pasteText(d); else say("Not valid Base64 text"); }); break;
        case "secrets": Clipboard.forgetSecrets(); say("Forgot everything that looked like a secret"); break;
        case "wipe":
            if (mode === "confirmWipe") { setMode("browse"); Clipboard.wipe(); say("History cleared; pins kept"); }
            else { setMode("confirmWipe"); wipeWindow.restart(); say(wipeAsk, 0, "wipe"); }
            break;
        }
    }
    function runDictation(id) {
        const e = entry;
        if (id === "reveal" && e && e.secret) revealed = !revealed;
        if (id === "paste" && e && e.hasClean) Clipboard.pasteDictation(e, "clean");
        if (id === "copy" && e && e.hasRaw) Clipboard.pasteDictation(e, "raw");
        if (Clipboard.dictationBusy) return;
        if (id === "retry" && e && e.retry) Clipboard.dictationAction("retry", e.id);
        if (id === "delete" && e) {
            anchorAround([curKey]);
            Clipboard.dictationAction("delete", e.id);
        }
        if (id === "wipe" && Clipboard.dictationItems.length) {
            if (confirmWipe) { setMode("browse"); Clipboard.dictationAction("clear"); }
            else { setMode("confirmWipe"); wipeWindow.restart(); say(wipeAsk, 0, "wipe"); }
        }
    }
    function runShot(id) {
        const e = entry;
        if (!e) return;
        if (id === "paste") Clipboard.annotateShot(e.path);
        else if (id === "copy") Clipboard.copyShotFile(e.path);
        else if (id === "open") { Clipboard.open = false; Apps.open(e.path); }
        else if (id === "rename" && !Clipboard.shotBusy) {
            say("Renaming…", true);
            Clipboard.renameShot(e.path);
        }
    }
    Connections {
        target: Clipboard
        function onDictationActionDone(action, ok) {
            if (!root.open || !root.dictation) return;
            if (action === "retry") root.say(ok ? "Dictation re-cleaned" : "Cleanup found no change or couldn’t finish");
            if (action === "delete") root.say(ok ? "Dictation deleted" : "Couldn’t delete dictation");
            if (action === "clear") root.say(ok ? "Dictations cleared" : "Couldn’t clear dictations");
        }
        function onShotActionDone(action, ok, detail) {
            if (!root.open || !root.shots) return;
            if (action === "rename") root.say(ok ? (detail ? "Renamed to " + detail : "Already named") : "Couldn't rename screenshot");
        }
    }

    // Naming a screenshot before it's saved (⌃S on an image): mode "naming".
    property Item nameField: null
    function finishNaming(save) {
        const e = entry;
        setMode("browse");
        if (!save || !e) return;
        Clipboard.capture(["save-as", Clipboard.ref(e), nameField.text.trim()],
                          path => say(path ? "Saved " + path.replace(Quickshell.env("HOME"), "~") : "Couldn't save"));
    }

    // Clear history asks first (mode "confirmWipe"): a second ⌃⇧⌫ within the
    // window clears it; any other key, Esc or the window ending calls it off.
    readonly property string wipeAsk: dictation ? "Clear all dictations? This can’t be undone."
        : "Press Ctrl+Shift+Backspace again to clear all history · it can't be undone"
    Timer { id: wipeWindow; interval: 3000; onTriggered: root.leave("confirmWipe") }

    // A short line of feedback over the footer; `ms` keeps it up longer.
    property string status: ""
    // What the line offers to the pointer as well as its key: "undo" (a
    // delete, ⌃Z) or "wipe" (clearing history, ⌃⇧⌫ again).
    property string statusAct: ""
    readonly property int statusMs: 2600
    function say(msg, ms, act) { status = msg; Announce.say(msg, { key: "clipboard" }); statusAct = act || ""; statusTimer.interval = typeof ms === "number" && ms > 0 ? ms : statusMs; statusTimer.restart(); }
    Timer { id: statusTimer; interval: root.statusMs; onTriggered: { root.status = ""; root.statusAct = ""; } }

    // Deleting is held for Theme.undoMs (Clipboard.hold): ⌃Z brings the
    // latest delete back where it was, a multi-selection all together.
    function deleted(n) { if (n > 0) say((n > 1 ? "Deleted " + n : "Deleted") + " · Ctrl+Z to undo", Theme.undoMs, "undo"); }
    function undoDelete() {
        const keys = Clipboard.undo();
        if (!keys) return false;
        anchorKey = "";
        const back = keys.filter(k => entries.some(r => r.key === k));
        if (back.length) selKey = back[0];
        if (back.length > 1) { const m = {}; for (const k of back) m[k] = true; marked = m; }
        say(keys.length > 1 ? "Restored " + keys.length : "Restored");
        return true;
    }

    function toggleQuickLook() { if (qlOpen) setMode("browse"); else openQuickLook(); }
    function openQuickLook() {
        if (!quickLook || !entry || dictation) return false;
        selKey = curKey;
        quickLook.entry = entry;
        quickLook.from = selRow ? selRow.markItem.mapToItem(quickLook, 0, 0, selRow.markItem.width, selRow.markItem.height)
                                : Qt.rect(quickLook.width / 2 - 16, quickLook.height / 2 - 16, 32, 32);
        setMode("quicklook");
        // An image or a file preview opens big: the island grows to the reading size with it (a tall screenshot
        // fitted into the shelf's height came out a few hundred pixels wide).
        if (["image", "files"].includes(entry.kind) || entry.kind === "path") reading = true;
        return true;
    }
    onEntryChanged: if (quickLook && qlOpen) {
        if (!entry) { setMode("browse"); return; }
        if (quickLook.entry && Clipboard.ref(quickLook.entry) === Clipboard.ref(entry)) return;
        quickLook.entry = entry;
        if (selRow) quickLook.from = selRow.markItem.mapToItem(quickLook, 0, 0, selRow.markItem.width, selRow.markItem.height);
    }

    // ── Presentation helpers (cards and Quick Look use these) ─────────────
    function iconOf(e) {
        if (e.secret) return "key";
        return e.dictation ? "microphone" : ({ link: "link", path: "folder", email: "envelope", code: "code", file: "file", files: "file", image: "image", color: "palette" })[e.kind] || "text-t";
    }
    function ago(t) {
        if (!t) return "";
        const m = Math.floor((Date.now() - t) / 60000);
        return m < 1 ? "now" : m < 60 ? m + "m" : m < 1440 ? Math.floor(m / 60) + "h" : Math.floor(m / 1440) + "d";
    }
    function kindOf(e) {
        return e.secret ? "Secret" : ({ image: "Image", link: "Link", path: "Path", email: "Email", code: "Code", color: "Color", file: "File" })[e.kind] || "Text";
    }
    function metaOf(e) {
        const parts = [e.dictation && !e.secret ? e.status : kindOf(e)];
        if (e.kind === "image") parts.push([e.ext.toUpperCase(), e.size].filter(x => x).join(" · "));
        const t = timeOf(e);
        if (t) parts.push(ago(t));
        return parts.filter(x => x).join("  ·  ");
    }
    function detailOf(e, full) {
        if (e.shot) return e.title || "Screenshot";
        if (e.kind === "image") return [e.ext.toUpperCase(), e.dims.replace("x", " × "), e.size].filter(x => x).join("  ·  ");
        const t = full || e.preview;
        const lines = t ? t.split("\n").length : 0;
        const count = e.dictation ? e.chars : t.length;
        return count.toLocaleString() + (count === 1 ? " character" : " characters") + (lines > 1 ? "  ·  " + lines + " lines" : "");
    }
    function colorOf(s) {
        s = s.trim();
        let m = s.match(/^rgba?\(\s*([\d.]+%?)[\s,]+([\d.]+%?)[\s,]+([\d.]+%?)(?:[\s,\/]+([\d.]+%?))?\s*\)$/i);
        const n = (v, max) => v.endsWith("%") ? parseFloat(v) / 100 : parseFloat(v) / max;
        if (m) return Qt.rgba(n(m[1], 255), n(m[2], 255), n(m[3], 255), m[4] ? n(m[4], 1) : 1);
        m = s.match(/^hsla?\(\s*([\d.]+)(?:deg)?[\s,]+([\d.]+)%[\s,]+([\d.]+)%(?:[\s,\/]+([\d.]+%?))?\s*\)$/i);
        if (m) return Qt.hsla(parseFloat(m[1]) / 360, parseFloat(m[2]) / 100, parseFloat(m[3]) / 100, m[4] ? n(m[4], 1) : 1);
        return Qt.color(s);
    }
    function colorValues(c) {
        const h = v => Math.round(v * 255).toString(16).padStart(2, "0");
        return [
            "#" + h(c.r) + h(c.g) + h(c.b) + (c.a < 1 ? h(c.a) : ""),
            `rgb(${Math.round(c.r * 255)}, ${Math.round(c.g * 255)}, ${Math.round(c.b * 255)})`,
            `hsl(${Math.round(Math.max(0, c.hslHue) * 360)}, ${Math.round(c.hslSaturation * 100)}%, ${Math.round(c.hslLightness * 100)}%)`
        ];
    }

    // ── The island's states ──────────────────────────────────────────────
    // Live: a copy shows in the pill for a moment (not while the shelf is open).
    property var toastEntry: null
    property bool toasting: false
    property var toastScreen: null
    Connections {
        target: Clipboard
        function onCopied(e) {
            if (Clipboard.open) return;
            if (e && e.kind === "image" && Date.now() - Notifs.lastShotAt < 2500) return;
            root.toastEntry = e;
            root.toastScreen = Screens.focused;
            root.toasting = true;
            toastTimer.restart();
        }
    }
    Connections {
        target: Notifs
        function onLastShotAtChanged() {
            if (root.toasting && root.toastEntry && root.toastEntry.kind === "image") {
                root.toasting = false;
                toastTimer.stop();
            }
        }
    }
    Timer { id: toastTimer; interval: 1900; onTriggered: root.toasting = false }

    // Recording (state in the Clipboard service): the island's dot and
    // RecordSatellite show it; after a stop the pill shows "Recording saved".
    readonly property bool saved: Clipboard.recSaved !== null
    readonly property bool setup: Clipboard.recordSetup
    // The island is open as the shelf (Super+V) or the recording setup.
    readonly property bool expanded: open || setup
    function elapsed(s) { s = Math.max(0, Math.floor(s)); return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0"); }
    // A copied image's pill: a click opens it in Satty to annotate.
    function pillClicked() {
        if (saved) { Apps.open(Clipboard.recSaved.path); Clipboard.recSaved = null; return; }
        const e = toastEntry;
        if (e && e.kind === "image") {
            const src = Clipboard.thumb(e).replace(/^file:\/\//, "");
            if (src) {
                const out = Quickshell.env("HOME") + "/Pictures/Screenshots/Screenshot_" + new Date().toISOString().replace(/[-:T]/g, "").slice(0, 15) + ".png";
                Apps.run(["sh", "-c", 'if rb=$("$1" --which 2>/dev/null); then exec "$rb" annotate "$2"; fi; exec satty --filename "$2" --output-filename "$3" --copy-command wl-copy --early-exit', "annotate", Paths.bin + "/kuwai-reaper", src, out]);
                toasting = false;
            }
        } else Clipboard.toggle("all");
    }

    // pill: 0 gone → 1 there (it swells out of a dot). melt: 0 pill → 1 shelf.
    Spring { id: pill; tier: Theme.springFast; epsilon: 0.002; target: root.expanded || root.toasting || root.saved || melt.value > 0.02 ? 1 : 0 }
    Spring { id: melt; tier: root.expanded ? Theme.surfaceKeyIn : Theme.surfaceKeyOut; epsilon: 0.001; target: root.expanded ? 1 : 0 }
    Spring { id: read; tier: root.reading ? Theme.surfaceIn : Theme.surfaceOut; epsilon: 0.001; target: root.open && root.reading ? 1 : 0 }
    readonly property Spring pillSpring: pill
    readonly property Spring meltSpring: melt
    readonly property Spring readSpring: read
    readonly property ClipboardKeys shelfKeys: ClipboardKeys { panel: root }
    property Item searchKeys: Item {
        Keys.onPressed: event => root.key(event)
        Keys.onReleased: event => { if (event.key === Qt.Key_Alt) root.altHeld = false; }
    }
    property Item nameKeys: Item {
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { root.finishNaming(true); event.accepted = true; }
            else if (event.key === Qt.Key_Escape) { root.finishNaming(false); event.accepted = true; }
            else Readline.handleKey(root.nameField, event);
        }
    }
    property Item namingKeys: Item { Keys.onEscapePressed: root.finishNaming(false) }
    readonly property bool shownAtAll: expanded || toasting || saved || pill.value > 0.003 || melt.value > 0.003
    readonly property var hostScreen: expanded ? (Clipboard.screen || Quickshell.screens[0]) : (toastScreen || Clipboard.screen || Quickshell.screens[0])

    // The shelf, Quick Look and the recording setup are built when the
    // island first opens as one (on the screen that shows it) and kept a few
    // minutes after it closes, then released: ~100 MB that sat unused while
    // only the pill (or nothing) showed. The surfaces stay mapped as before.
    property bool warm: false
    property bool catching: false
    readonly property bool away: Saver.showing || Saver.locked || Saver.screensOff
    function warmUp() { warm = true; coolDown.stop(); }
    function clearWarmRefs() {
        selRow = null;
        searchField = null;
        listView = null;
        actionMenu = null;
        filterMenu = null;
        quickLook = null;
        typeButton = null;
        actionsButton = null;
        tips = null;
        keySheet = null;
        datePicker = null;
        dateButton = null;
        setupPanel = null;
    }
    function dropWarm() {
        if (root.expanded || melt.value > 0.003) return;
        if (!warm) return;
        coolDown.stop();
        warm = false;
        clearWarmRefs();
        if (typeof gc === "function") Qt.callLater(gc);
    }
    onAwayChanged: if (away) dropWarm()
    Timer { id: coolDown; interval: Theme.panelForgetMs; onTriggered: root.dropWarm() }
    onExpandedChanged: {
        if (expanded) {
            warmUp();
            dispatchSurface({ type: "open" });
        } else {
            dispatchSurface({ type: "close" });
            coolDown.restart();
        }
    }
    onSetupChanged: {
        if (setup && expanded) dispatchSurface({ type: "open" });
    }
    property Item setupPanel: null
    onOpenChanged: {
        altHeld = false;
        if (open) {
            dispatchSurface({ type: "open" });
            toasting = false;
            toastEntry = null;
            if (catching) { focusSearch(); return; }
            query = "";
            if (searchField) searchField.text = "";
            filter = Clipboard.startFilter;
            if (dictation) Clipboard.refreshDictation();
            setMode("browse");
            first();
            status = "";
            setDate(0, 0, "");
            reading = false;
            focusSearch();
            Qt.callLater(root.focusSearch);
            if (Theme.reduceMotion) { pill.settle(); melt.settle(); }
        } else {
            if (curKey) lastKey = curKey;
            setMode("browse");
            if (Theme.reduceMotion) { pill.settle(); melt.settle(); }
        }
    }
    // Left alone, it puts itself away: 45s without a key or the pointer on
    // it (never while you're reading, editing or in a menu).
    property bool pointerIn: false
    readonly property bool busy: pointerIn || reading || ClipState.holdsOpen(mode)
    function touched() { if (open && !busy) idle.restart(); }
    onBusyChanged: if (open && !busy) idle.restart(); else idle.stop()
    Timer {
        id: idle
        interval: 45000
        running: root.open && !root.busy
        onTriggered: Clipboard.open = false
    }
    Timer {
        id: armTimer
        property int seq: 0
        interval: Theme.microMs
        onTriggered: {
            if (!root.expanded) return;
            root.dispatchSurface({ type: "armed", seq: seq });
            if (root.setup && root.setupPanel) root.setupPanel.forceActiveFocus();
            else if (root.open) root.focusSearch();
        }
    }

    // ── Surface: one per monitor, mapped for good (1×1 while idle) ────────
    IpcHandler {
        target: "clipshelf"
        function keys(): string {
            const s = surfaces.instances.find(x => x.item && x.item.hosts);
            const w = s ? s.item : null;
            return JSON.stringify(w ? w.keyProbe.report() : KeyProbe.describe(false, null, false));
        }
    }
    Variants {
        id: surfaces
        model: Quickshell.screens
        LazyLoader {
            id: slot
            required property ShellScreen modelData
            active: (root.shownAtAll || root.warm) && root.hostScreen === modelData
            ClipboardWindow {
                id: win
                panel: root
                modelData: slot.modelData
                Item {
                    focus: true
                    Keys.forwardTo: root.setup && root.setupPanel ? [root.setupPanel] : []
                    Keys.onPressed: event => {
                        if (!win.hosts || !root.open) return;
                        if (!root.searchField && event.text >= " " && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier))) { root.query += event.text; event.accepted = true; }
                        else root.key(event);
                    }
                }
            }
        }
    }

    function key(event) { shelfKeys.key(event); }
}
