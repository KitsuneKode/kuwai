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
import "../island/panelSwipe.mjs" as PanelSwipe
import "../../services/keyProbe.mjs" as KeyProbe

Scope {
    id: root
    signal dragPulled(real up)
    signal dragReleased(real vy)
    signal dragCanceled()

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
    readonly property var atKinds: {
        const out = [];
        const re = /(^|\s)@([a-z]+)\b/gi;
        let m;
        while ((m = re.exec(query)) !== null) { const k = kindAliases[m[2].toLowerCase()]; if (k && out.indexOf(k) < 0) out.push(k); }
        return out;
    }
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
        const idx = keys.map(k => entries.findIndex(r => r.key === k)).filter(i => i >= 0);
        if (!idx.length) { anchorKey = ""; return; }
        const gone = new Set(keys);
        const after = entries.slice(Math.max(...idx) + 1).find(r => !gone.has(r.key));
        const before = entries.slice(0, Math.min(...idx)).reverse().find(r => !gone.has(r.key));
        anchorKey = (after || before || { key: "" }).key;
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
        for (const k in marked) if (entries.some(r => r.key === k)) keep[k] = true;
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
        list.forEach((e, i) => withText(e, t => { parts[i] = t; if (--left === 0) cb(parts.join("\n")); }));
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
    onCurKeyChanged: { revealed = false; retarget(); }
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
                { id: "ocr", label: "Copy OCR text", glyph: "\u{f05e7}", keys: ["Ctrl", "O"] },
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
        if (txt) a.push({ id: "edit", label: "Edit, then paste", glyph: "\u{f03eb}", keys: ["Ctrl", "E"], section: "Entry" });
        if (txt) a.push({ id: "nvim", label: "Edit in Neovim (the edit is copied)", glyph: "\u{f06e5}", keys: ["Ctrl", "Shift", "E"], section: "Entry" });
        if (img) {
            a.push({ id: "ocr", label: "Copy text from image", glyph: "\u{f05e7}", keys: ["Ctrl", "O"], section: "Image" });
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
        if (shots) { runShot(id); return; }
        if (markedCount && runMarked(id)) return;
        const e = entry;
        if (!e && id !== "wipe") return;
        switch (id) {
        case "paste": Clipboard.paste(e); break;
        case "copy": Clipboard.copy(e); break;
        case "open": Clipboard.openWith(e); break;
        case "pin": say(Clipboard.isPinned(e) ? "Unpinned" : "Pinned"); anchorAround([curKey]); Clipboard.togglePin(e); break;
        case "quicklook": toggleQuickLook(); break;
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
        case "ocr":
            say("Reading text…", true);
            Clipboard.ocr(e, txt => {
                if (!txt) { say("No text found in the image"); return; }
                Clipboard.run(["copy-text", "-"], txt);
                say(`Copied ${txt.length.toLocaleString()} characters of text`);
            });
            break;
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
        else if (id === "ocr") {
            if (e.ocr) {
                Clipboard.run(["copy-text", "-"], e.ocr);
                say(`Copied ${e.ocr.length.toLocaleString()} characters of text`);
            } else {
                say("No text indexed in this screenshot");
            }
        } else if (id === "rename" && !Clipboard.shotBusy) {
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
    readonly property var keySections: dictation ? [
        { title: "Dictation", items: [
            { k: ["↵"], t: "Paste cleaned text" },
            { k: ["Shift", "↵"], t: "Paste raw text" },
            { k: ["Ctrl", "K"], t: "Actions, including local re-clean" },
            { k: ["Shift", "Del"], t: "Delete the selected dictation" },
            { k: ["Ctrl", "Shift", "⌫"], t: "Clear dictations, twice" },
            { k: ["Ctrl", "Tab"], t: "Switch clipboard view" } ] }
    ] : [
        { title: "Paste and copy", items: [
            { k: ["↵"], t: "Paste into the window you came from" },
            { k: ["Shift", "↵"], t: "Copy, don't paste" },
            { k: ["Alt", "1–9"], t: "Paste the nth card (hold Alt to see)" },
            { k: ["Ctrl", "E"], t: "Edit, then paste" },
            { k: ["Ctrl", "Shift", "E"], t: "Edit in Neovim; the edit is copied" } ] },
        { title: "Look", items: [
            { k: ["Space"], t: "Quick Look" },
            { k: ["Shift", "Space"], t: "Read it large" },
            { k: ["Ctrl", "R"], t: "Rendered or raw (Markdown, code)" },
            { k: ["Ctrl", "H"], t: "Show or hide a secret" },
            { k: ["Ctrl", "↵"], t: "Open it where it belongs (Cider, browser…)" } ] },
        { title: "Move", items: [
            { k: ["←", "→"], t: "Move the caret, or change cards when search is empty" },
            { k: ["↑", "↓"], t: "Previous or next card, always" },
            { k: ["Shift", "← →"], t: "Search empty: mark several (Ctrl-click one, Shift-click a run, Ctrl+A all)" },
            { k: ["PgUp", "PgDn"], t: "Five at a time" },
            { k: ["Home", "End"], t: "First or last card when search is empty" },
            { k: ["Ctrl", "Tab"], t: "Next filter (Ctrl+Shift+Tab back)" },
            { k: ["⌫"], t: "Clear the filter (empty search)" } ] },
        { title: "Keep and tidy", items: [
            { k: ["Ctrl", "P"], t: "Pin or unpin" },
            { k: ["Shift", "Del"], t: "Delete the card when search is empty (or Ctrl+X)" },
            { k: ["Ctrl", "Z"], t: "Bring back what you just deleted" },
            { k: ["Ctrl", "Shift", "⌫"], t: "Clear history, twice (pins stay; no undo)" } ] },
        { title: "Images", items: [
            { k: ["Ctrl", "O"], t: "Copy the text in it (OCR)" },
            { k: ["Ctrl", "S"], t: "Save to Screenshots, named" } ] },
        { title: "When", items: [
            { k: ["Ctrl", "D"], t: "Calendar: a day, Shift-click a range" },
            { k: ["@today"], t: "Also @yesterday, @7d, @month" } ] },
        { title: "Search", items: [
            { k: ["'word"], t: "Exact match" },
            { k: ["^word"], t: "Starts with" },
            { k: ["word$"], t: "Ends with" },
            { k: ["!word"], t: "Leave out" },
            { k: ["Ctrl", "K"], t: "Every action for the card" },
            { k: ["Esc"], t: "Back out, one step at a time" },
            { k: ["Alt", "←"], t: "Back to where you were last time" } ] }
    ]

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
    function say(msg, ms, act) { status = msg; statusAct = act || ""; statusTimer.interval = typeof ms === "number" && ms > 0 ? ms : statusMs; statusTimer.restart(); }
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
        quickLook.entry = entry;
        quickLook.from = selRow ? selRow.markItem.mapToItem(quickLook, 0, 0, selRow.markItem.width, selRow.markItem.height)
                                : Qt.rect(quickLook.width / 2 - 16, quickLook.height / 2 - 16, 32, 32);
        setMode("quicklook");
        // An image or a file preview opens big: the island grows to the reading size with it (a tall screenshot
        // fitted into the shelf's height came out a few hundred pixels wide).
        if (["image", "files"].includes(entry.kind) || entry.kind === "path") reading = true;
        return true;
    }
    onEntryChanged: if (quickLook && qlOpen && entry) {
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
            root.toastEntry = e;
            root.toastScreen = Screens.focused;
            root.toasting = true;
            toastTimer.restart();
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
    readonly property bool shownAtAll: expanded || toasting || saved || pill.value > 0.003 || melt.value > 0.003
    readonly property var hostScreen: expanded ? (Clipboard.screen || Quickshell.screens[0]) : (toastScreen || Clipboard.screen || Quickshell.screens[0])

    // The shelf, Quick Look and the recording setup are built when the
    // island first opens as one (on the screen that shows it) and kept a few
    // minutes after it closes, then released: ~100 MB that sat unused while
    // only the pill (or nothing) showed. The surfaces stay mapped as before.
    property bool warm: false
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
            PanelWindow {
                id: win
                readonly property ShellScreen modelData: slot.modelData
                screen: modelData
                readonly property bool hosts: root.hostScreen === modelData
                readonly property Item keyProbe: keyProbeItem
                Item {
                    id: keyProbeItem
                    function report() { const it = Window.activeFocusItem; return Object.assign(KeyProbe.describe(Window.active, it, !!it), { focus: KeyProbe.focusFacts(it, it ? it.Accessible.name : "") }); }
                }
                readonly property bool up: hosts && root.shownAtAll
                property string boundScreen: ""
                onUpChanged: {
                    const n = (modelData ? modelData.name : "") || boundScreen;
                    if (n) { boundScreen = n; Island.setShelf(n, up); }
                }
                Component.onCompleted: {
                    boundScreen = modelData ? modelData.name : "";
                    if (boundScreen) Island.setShelf(boundScreen, up);
                }
                Component.onDestruction: if (boundScreen) Island.setShelf(boundScreen, false)

            // The shelf, and the pill it melts out of.
            readonly property real scrW: Theme.screenSize(modelData, "width", 1920)
            readonly property real scrH: Theme.screenSize(modelData, "height", 1080)
            readonly property real shelfW: root.setup ? 540 : Math.min(Theme.sp(1000), scrW - 80)
            readonly property real shelfH: root.setup ? 262 : root.headH + root.cardH + root.footH + Theme.sp(56)
            // Reading size: most of the screen, still clear of its edges.
            readonly property real readW: Math.min(1280, scrW - 80)
            readonly property real readH: Math.min(1020, scrH - 150)
            readonly property real rd: read.value
            readonly property real side: 64
            // The chip states (just copied, recording, saved) have their own
            // width; opening and closing the shelf go straight from and back to
            // the island's own shape, with no label pill in between.
            readonly property bool chip: root.toasting || root.saved
            readonly property real pillW: !chip ? (inIsland ? islandW : 180)
                : root.saved && !root.toasting ? savedRow.implicitWidth + 30
                : Math.max(170, Math.min(470, toastRow.implicitWidth + 36))
            // With the island bar, the clipboard *is* the island growing: it
            // starts from the island's own width, height and corners.
            readonly property bool inIsland: Settings.bar === "island"
            readonly property bool notch: inIsland && Settings.islandStyle !== "floating"
            readonly property real islandW: (Island.restShapes[modelData.name] ? Island.restShapes[modelData.name].w : 0) || Island.restWidths[modelData.name] || 220
            readonly property real pillH: inIsland ? 34 : 40

            anchors.top: true
            // 1×1 while idle: a full-size idle surface kept showing the shelf's
            // last frame on the other screen after it closed there.
            implicitWidth: up ? Math.max(shelfW, readW) + side * 2 : 1
            implicitHeight: up ? Math.max(shelfH, readH) + 96 : 1
            // On the island it must sit where the island is, not under the
            // island's reserved strip.
            exclusionMode: inIsland ? ExclusionMode.Ignore : ExclusionMode.Normal
            color: "transparent"
            WlrLayershell.namespace: "kuwai-island"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: up && root.expanded && !Island.authShowing ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            mask: Region {
                item: win.up && (root.expanded || root.toasting || root.saved) ? frame : null
                Region { item: win.up && root.expanded && win.dragClosing ? dragMask : null }
            }

            property real pull: 0
            property bool dragClosing: false
            property bool committing: false
            Behavior on pull { enabled: !win.dragClosing && !win.committing; NumberAnimation { duration: Theme.settleMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            function applyPull(up) {
                if (!win.hosts || !root.expanded) return;
                dragClosing = true;
                pull = PanelSwipe.pullFor(up, Math.max(0, baseH - win.pillH));
            }
            function finishPull(vy) {
                if (!win.hosts) return;
                dragClosing = false;
                if (!root.expanded || !PanelSwipe.closes(pull, vy, Theme.swipeThreshold, Theme.swipeFlick)) { pull = 0; return; }
                const span = Math.max(1, win.shelfH - win.pillH);
                const frac = Math.max(0, Math.min(1, (baseH - pull - win.pillH) / span));
                committing = true;
                melt.value = Math.pow(frac, 1 / 0.78);
                melt.velocity = Math.min(0, vy * 1000 / span);
                pull = 0;
                committing = false;
                Clipboard.open = false;
                Clipboard.recordSetup = false;
            }
            function cancelPull() {
                if (!win.hosts) return;
                dragClosing = false;
                pull = 0;
            }
            Connections {
                target: root
                enabled: win.hosts
                function onDragPulled(up) { win.applyPull(up); }
                function onDragReleased(vy) { win.finishPull(vy); }
                function onDragCanceled() { win.cancelPull(); }
            }
            Connections {
                target: root
                function onExpandedChanged() { if (!root.expanded) { win.dragClosing = false; win.pull = 0; } }
            }

            HyprlandFocusGrab {
                windows: [win]
                active: win.up && root.expanded && root.surfaceOut.grabActive && !Island.authShowing
                onCleared: root.dispatchSurface({ type: "grabCleared" })
            }
            HoverHandler { id: winHover; onHoveredChanged: if (win.hosts) root.pointerIn = hovered }
            Item {
                id: dragMask
                visible: win.up && root.expanded && win.dragClosing
                x: frame.x; y: frame.y
                width: frame.width
                height: Math.max(frame.height, win.baseH)
            }
            Item {
                focus: true
                Keys.forwardTo: root.setup && root.setupPanel ? [root.setupPanel] : []
                Keys.onPressed: event => {
                    if (!win.hosts || !root.open) return;
                    if (!root.searchField && event.text >= " " && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier))) { root.query += event.text; event.accepted = true; }
                    else root.key(event);
                }
            }

            function lerp(a, b, k) { return a + (b - a) * k; }
            readonly property real m: melt.value
            readonly property real pv: pill.value
            // Height runs a little ahead of width: it melts down, not scales.
            readonly property real mh: Math.pow(Math.max(0, Math.min(1, m)), 0.78)
            readonly property real baseH: Math.max(1, win.lerp(win.lerp(win.pillH, win.shelfH, win.mh), win.readH, win.rd))
            readonly property real ear: win.notch ? 9 + 5 * Math.max(0, Math.min(1, (frame.height - win.pillH) / 24)) : 0
            readonly property real shapeRadius: win.lerp(win.notch ? 14 : win.pillH / 2, 30, Math.min(1, win.m))

            Elevation { target: frame; radius: Math.min(frame.height / 2, win.shapeRadius); strength: Math.min(1, win.pv) * (0.55 + 0.45 * Math.min(1, win.m)) }
            NotchShape {
                visible: win.notch && frame.visible
                x: frame.x - win.ear
                y: frame.y
                ear: win.ear
                w: frame.width
                h: frame.height
                radius: win.shapeRadius
                fill: Qt.rgba(0, 0, 0, 0.94)
                expand: Math.min(1, win.m)
                capH: win.pillH
                drawStroke: !clipRim.visible || clipRim.strength < 0.25
                strokeLevel: clipRim.visible ? 1 - clipRim.strength / 0.25 : 1
                opacity: frame.opacity
            }
            LiquidRim {
                id: clipRim
                visible: win.up && frame.visible
                x: frame.x - (win.notch ? win.ear : 0)
                y: frame.y
                width: frame.width + (win.notch ? win.ear * 2 : 0)
                height: frame.height
                ear: win.notch ? win.ear : 0
                radius: win.notch ? win.shapeRadius : Math.min(frame.height / 2, 30)
                full: win.notch ? 0 : 1
                strength: Math.min(1, win.m)
                light: winHover.hovered && !Theme.reduceMotion
                    ? Qt.point(winHover.point.position.x - x, winHover.point.position.y - y)
                    : Qt.point(width * 0.22, height + 90)
                opacity: frame.opacity
            }
            Rectangle {
                id: frame
                visible: win.up
                // Grows from the island's own size when the island is the bar.
                readonly property real baseW: win.lerp(win.inIsland ? win.islandW : 44, win.pillW, Math.min(1, win.pv))
                width: Math.max(1, win.lerp(win.lerp(baseW, win.shelfW, win.m), win.readW, win.rd))
                height: Math.max(1, win.baseH - win.pull)
                x: Math.round((win.width - width) / 2)
                // With the island bar, the clipboard is the island growing:
                // flush with the top edge (or the floating pill's place), black.
                y: win.inIsland ? (win.notch ? 0 : 6) : 6
                // From the island's own corners (a floating capsule's are half
                // its height; the notch's 14) to the shelf's 30 (matching IslandBar).
                radius: win.shapeRadius
                // The same liquid glass (and grain) as the center and the
                // toasts: one material across kuwai. The pill is the
                // glass's elevated tint, a touch denser so words read on it.
                color: "transparent"
                opacity: Math.min(1, win.pv * 2.5)
                clip: true
                GlassCard {
                    visible: !win.notch
                    anchors.fill: parent
                    radius: frame.radius
                    tint: win.inIsland ? Qt.rgba(0, 0, 0, 0.9) : Theme.glassTintElevated
                }

                // ── Pill: what was just copied ───────────────────────────
                Row {
                    id: toastRow
                    anchors.centerIn: parent
                    spacing: 10
                    opacity: root.toasting ? Math.max(0, 1 - win.m * 4) : 0
                    visible: opacity > 0.01
                    readonly property var e: root.toastEntry
                    ClippingRectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 24; height: 24; radius: 7
                        color: toastRow.e && toastRow.e.kind === "color" ? root.colorOf(toastRow.e.preview) : Theme.wash(2)
                        Image {
                            anchors.fill: parent
                            visible: toastRow.e && toastRow.e.kind === "image"
                            source: visible ? Clipboard.thumb(toastRow.e) : ""
                            sourceSize: Qt.size(64, 64)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false
                        }
                        ImageEdge { radius: 7; visible: toastRow.e && toastRow.e.kind === "image" }
                        Icon {
                            anchors.centerIn: parent
                            visible: !(toastRow.e && (toastRow.e.kind === "image" || toastRow.e.kind === "color"))
                            name: toastRow.e ? root.iconOf(toastRow.e) : "clipboard"
                            size: Theme.sp(Theme.glyphS)
                            color: toastRow.e && toastRow.e.secret ? Theme.orange : Theme.textSecondary
                        }
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.open && !root.toastEntry ? "Clipboard" : "Copied"
                        size: Theme.tBody
                        weight: Theme.wSemibold
                        color: Theme.green
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, 220)
                        elide: Text.ElideRight
                        text: !toastRow.e ? ""
                            : toastRow.e.kind === "image" ? "Image " + toastRow.e.dims.replace("x", " × ")
                            : toastRow.e.secret ? "Something secret (hidden)"
                            : toastRow.e.preview.replace(/\s+/g, " ").slice(0, 80)
                        size: Theme.tBody
                        color: Theme.textSecondary
                    }
                }

                // ── Pill: recording saved ────────────────────────────────
                Row {
                    id: savedRow
                    anchors.centerIn: parent
                    spacing: 10
                    opacity: root.saved && !root.toasting ? Math.max(0, 1 - win.m * 4) : 0
                    visible: opacity > 0.01
                    Icon { anchors.verticalCenter: parent.verticalCenter; name: "check"; style: "bold"; size: Theme.sp(Theme.glyphS); color: Theme.green }
                    Label { anchors.verticalCenter: parent.verticalCenter; text: root.saved ? root.elapsed(Clipboard.recSaved.duration) : ""; size: Theme.tBody; rounded: true; weight: Theme.wSemibold; tabular: true }
                    Label { anchors.verticalCenter: parent.verticalCenter; text: "Recording saved · click to open"; size: Theme.tBody; color: Theme.textSecondary }
                    ClippingRectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.saved && Clipboard.recSaved.thumb !== ""
                        width: 46; height: 28; radius: 7
                        color: Theme.wash(2)
                        Image { anchors.fill: parent; source: parent.visible ? "file://" + Clipboard.recSaved.thumb : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: false; sourceSize: Qt.size(92, 56) }
                    }
                }
                // The pill is a button while it's a pill: stop a recording, annotate a copied image.
                MouseArea {
                    anchors.fill: parent
                    enabled: !root.expanded
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.pillClicked()
                }
                // Screen readers: the shelf is the clipboard; the pill is the button it is.
                Accessible.role: root.expanded ? Accessible.Pane : Accessible.Button
                Accessible.name: root.expanded ? "Clipboard"
                    : root.saved ? "Recording saved, open it"
                    : root.toastEntry && root.toastEntry.kind === "image" ? "Copied image, annotate it"
                    : "Copied, open the clipboard"
                Accessible.onPressAction: if (!root.expanded) root.pillClicked()

                // ── Shelf ────────────────────────────────────────────────
                Loader {
                    active: win.hosts && root.warm
                    asynchronous: true
                    // Laid out at the shelf's size, pinned to its centre: the
                    // growing island reveals it.
                    x: Math.round((frame.width - win.shelfW) / 2)
                    y: win.pull > 0 ? -win.pull : 0
                    width: win.shelfW
                    height: win.shelfH
                    opacity: (root.setup ? 0 : Math.max(0, Math.min(1, (win.m - 0.5) / 0.4))) * (1 - 0.5 * Math.min(1, Math.max(0, win.pull) / Math.max(80, win.shelfH * 0.35)))
                    visible: opacity > 0.01 || root.open || win.dragClosing
                    sourceComponent: shelfBody
                }
                Loader {
                    active: win.hosts && root.setup
                    anchors.fill: parent
                    opacity: root.setup ? Math.max(0, Math.min(1, (win.m - 0.55) / 0.4)) : 0
                    visible: opacity > 0.01
                    sourceComponent: RecordSetup { id: rs; panel: root; Component.onCompleted: root.setupPanel = rs; Component.onDestruction: if (root.setupPanel === rs) root.setupPanel = null }
                }
                // Quick Look lives on the island itself, so reading can grow
                // it past the shelf.
                Loader {
                    anchors.fill: parent
                    active: win.hosts && root.warm
                    asynchronous: true
                    z: 30
                    sourceComponent: QuickLook { panel: root }
                    onLoaded: root.quickLook = item
                }
                Item {
                    id: clipGrabber
                    z: 50
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: frame.height - height
                    width: Math.min(frame.width - 300, 180)
                    height: Theme.s5
                    visible: root.expanded && !root.reading && !root.setup && width >= 48 && frame.height >= win.pillH + height
                    Accessible.role: Accessible.Button
                    Accessible.name: "Close clipboard"
                    Accessible.onPressAction: Clipboard.open = false
                    MouseArea {
                        id: clipGrabArea
                        anchors.fill: parent
                        hoverEnabled: true
                        preventStealing: true
                        cursorShape: dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        readonly property Fling fling: Fling {}
                        property real pressY: 0
                        property bool dragging: false
                        onPressed: mouse => {
                            pressY = mapToItem(win.contentItem, mouse.x, mouse.y).y;
                            dragging = false;
                            fling.reset();
                            fling.add(0, 0);
                        }
                        onPositionChanged: mouse => {
                            if (!pressed) return;
                            const dy = mapToItem(win.contentItem, mouse.x, mouse.y).y - pressY;
                            if (!dragging && Math.abs(dy) < 4) return;
                            dragging = true;
                            fling.add(0, dy);
                            win.applyPull(-dy);
                        }
                        onReleased: {
                            const was = dragging;
                            dragging = false;
                            if (was) win.finishPull(fling.vy());
                        }
                        onCanceled: {
                            const was = dragging;
                            dragging = false;
                            if (was) win.cancelPull();
                        }
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: parent.height - height - Theme.s1 - 1
                        width: 32; height: 3; radius: height / 2
                        color: clipGrabArea.dragging || clipGrabArea.containsMouse ? Theme.edge(4) : Theme.edge(1)
                        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                    }
                }
            }
        }
        }
    }

    Component {
        id: shelfBody
        Item {
            id: bodyRoot

            // ── Search ───────────────────────────────────────────────────
            Item {
                id: head
                anchors { left: parent.left; right: parent.right; top: parent.top }
                height: root.headH
                DragHandler {
                    target: null
                    xAxis.enabled: false
                    dragThreshold: 4
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen | PointerDevice.TouchPad
                    readonly property Fling fling: Fling {}
                    property bool canceled: false
                    onCanceled: canceled = true
                    onActiveChanged: {
                        if (active) {
                            canceled = false;
                            fling.reset();
                            fling.add(0, 0);
                            const dy0 = centroid.scenePosition.y - centroid.scenePressPosition.y;
                            if (dy0 !== 0) { fling.add(0, dy0); root.dragPulled(-dy0); }
                            return;
                        }
                        if (canceled) { root.dragCanceled(); return; }
                        root.dragReleased(fling.vy());
                    }
                    onCentroidChanged: {
                        if (!active) return;
                        const dy = centroid.scenePosition.y - centroid.scenePressPosition.y;
                        fling.add(0, dy);
                        root.dragPulled(-dy);
                    }
                }
                Icon {
                    id: glyph
                    x: 20
                    anchors.verticalCenter: parent.verticalCenter
                    name: "magnifying-glass"
                    size: Theme.sp(Theme.glyphM)
                    color: Theme.textTertiary
                }
                Rectangle {
                    id: scope
                    visible: root.filter !== "all"
                    anchors { left: glyph.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
                    width: visible ? scopeRow.implicitWidth + 16 : 0
                    height: Theme.sp(26); radius: Theme.r1
                    color: Qt.alpha(Theme.accent, 0.20)
                    border.width: 1
                    border.color: Qt.alpha(Theme.accent, 0.45)
                    Row {
                        id: scopeRow
                        anchors.centerIn: parent
                        spacing: 6
                        Label { anchors.verticalCenter: parent.verticalCenter; text: root.filterLabel(root.filter); size: Theme.tSub; weight: Theme.wSemibold }
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "x"; style: "bold"; size: Theme.sp(Theme.tCaption); color: Theme.textSecondary }
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: root.tip(scope, containsMouse, "Show everything", ["⌫"])
                        onClicked: { root.tip(scope, false); root.filter = "all"; root.focusSearch(); }
                    }
                    Accessible.role: Accessible.Button
                    Accessible.name: "Clear the filter " + root.filterLabel(root.filter) + ", show everything"
                    Accessible.onPressAction: { root.filter = "all"; root.focusSearch(); }
                }
                Rectangle {
                    id: whenTag
                    visible: root.whenLabel !== "" && !root.typedDate
                    anchors { left: scope.visible ? scope.right : glyph.right; leftMargin: scope.visible ? 6 : 10; verticalCenter: parent.verticalCenter }
                    width: visible ? whenRow.implicitWidth + 16 : 0
                    height: Theme.sp(26); radius: Theme.r1
                    color: Qt.alpha(Theme.orange, 0.20)
                    border.width: 1
                    border.color: Qt.alpha(Theme.orange, 0.42)
                    Row {
                        id: whenRow
                        anchors.centerIn: parent
                        spacing: 6
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "calendar"; size: Theme.sp(Theme.tCaption); color: Theme.orange }
                        Label { anchors.verticalCenter: parent.verticalCenter; text: root.whenLabel; size: Theme.tSub; weight: Theme.wSemibold }
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "x"; style: "bold"; size: Theme.sp(Theme.tCaption); color: Theme.textSecondary }
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: root.tip(whenTag, containsMouse, "Any time")
                        onClicked: { root.tip(whenTag, false); root.setDate(0, 0, ""); root.focusSearch(); }
                    }
                    Accessible.role: Accessible.Button
                    Accessible.name: "Clear the date " + root.whenLabel + ", any time"
                    Accessible.onPressAction: { root.setDate(0, 0, ""); root.focusSearch(); }
                }
                TextInput {
                    id: search
                    Component.onCompleted: {
                        root.searchField = search;
                        if (root.query) { search.text = root.query; search.cursorPosition = search.length; }
                        if (root.open) search.forceActiveFocus();
                    }
                    Component.onDestruction: if (root.searchField === search) root.searchField = null
                    anchors { left: whenTag.visible ? whenTag.right : scope.visible ? scope.right : glyph.right; leftMargin: 12; right: dateBtn.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    color: Theme.textPrimary
                    selectionColor: Qt.alpha(Theme.accent, 0.45)
                    font.family: Theme.fontText
                    font.pixelSize: Theme.sp(Theme.tTitle3)
                    font.variableAxes: ({ "opsz": Theme.opszFor(Theme.tTitle3), "wght": Theme.wRegular })
                    font.letterSpacing: Theme.tracking(Theme.tTitle3, false)
                    renderType: Text.NativeRendering
                    cursorDelegate: SpringCaret {}
                    clip: true
                    onTextChanged: root.query = text
                    Label {
                        visible: search.text === ""
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.filter === "all" ? "Search" : "Search " + root.filterLabel(root.filter).toLowerCase()
                        size: Theme.tTitle3
                        color: Theme.textTertiary
                    }
                    Keys.onPressed: event => root.key(event)
                    Keys.onReleased: event => { if (event.key === Qt.Key_Alt) root.altHeld = false; }
                    Accessible.role: Accessible.EditableText
                    Accessible.name: "Search the clipboard"
                    Accessible.description: !root.entry ? "" : root.entry.secret ? "Hidden secret"
                        : root.entry.kind === "image" ? "Image" : String(root.entry.preview || "").replace(/\s+/g, " ").slice(0, 120)
                }
                Rectangle {
                    id: dateBtn
                    Component.onCompleted: root.dateButton = dateBtn
                    anchors { right: typeBtn.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    height: Theme.sp(30); radius: Theme.r2
                    width: dateRow.implicitWidth + 20
                    readonly property bool lit: root.mode === "date" || root.whenLabel !== ""
                    color: lit ? Qt.alpha(Theme.accent, 0.14) : dateArea.containsMouse ? Theme.pillHover : Theme.wash(2)
                    border.width: 1
                    border.color: lit ? Qt.alpha(Theme.accent, 0.45) : Theme.edge(1)
                    scale: dateArea.pressed && !Theme.reduceMotion ? Theme.pressScale : 1
                    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                    Behavior on scale { NumberAnimation { duration: Theme.pressMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    Row {
                        id: dateRow
                        anchors.centerIn: parent
                        spacing: 6
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "calendar"; size: Theme.sp(Theme.tSub); color: dateBtn.lit ? Theme.accent : Theme.textSecondary }
                        Label { anchors.verticalCenter: parent.verticalCenter; text: root.whenLabel || "Any time"; size: Theme.tSub; weight: Theme.wMedium }
                    }
                    MouseArea {
                        id: dateArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: root.tip(dateBtn, containsMouse && root.mode !== "date", "When it was copied", ["Ctrl", "D"])
                        onClicked: { root.tip(dateBtn, false); root.toggleMode("date"); root.focusSearch(); }
                    }
                    Accessible.role: Accessible.ButtonDropDown
                    Accessible.name: "When it was copied, " + (root.whenLabel || "any time")
                    Accessible.description: "Control D"
                    Accessible.expandable: true
                    Accessible.expanded: root.mode === "date"
                    Accessible.onPressAction: { root.toggleMode("date"); root.focusSearch(); }
                }
                // Close by mouse (Esc, a click outside, drag up, or the idle timeout too).
                Rectangle {
                    id: closeBtn
                    anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
                    width: Theme.sp(30); height: width; radius: Theme.r2
                    color: closeArea.containsMouse ? Theme.pillHover : "transparent"
                    border.width: closeArea.containsMouse ? 1 : 0
                    border.color: Theme.edge(1)
                    scale: closeArea.pressed && !Theme.reduceMotion ? Theme.pressScale : 1
                    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                    Behavior on scale { NumberAnimation { duration: closeArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    Icon { anchors.centerIn: parent; name: "x"; style: "bold"; size: Theme.sp(Theme.glyphS); color: closeArea.containsMouse ? Theme.textPrimary : Theme.textSecondary }
                    MouseArea {
                        id: closeArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: root.tip(closeBtn, containsMouse, "Close", ["Esc"])
                        onClicked: { root.tip(closeBtn, false); Clipboard.open = false; }
                    }
                    Accessible.role: Accessible.Button
                    Accessible.name: "Close"
                    Accessible.description: "Escape"
                    Accessible.onPressAction: Clipboard.open = false
                }
                Rectangle {
                    id: typeBtn
                    anchors { right: closeBtn.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    height: Theme.sp(30); radius: Theme.r2
                    width: typeRow.implicitWidth + 20
                    readonly property bool lit: root.mode === "filter" || root.filter !== "all"
                    color: lit ? Qt.alpha(Theme.accent, 0.14) : typeArea.containsMouse ? Theme.pillHover : Theme.wash(2)
                    border.width: 1
                    border.color: lit ? Qt.alpha(Theme.accent, 0.45) : Theme.edge(1)
                    scale: typeArea.pressed && !Theme.reduceMotion ? Theme.pressScale : 1
                    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                    Behavior on scale { NumberAnimation { duration: Theme.pressMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    Row {
                        id: typeRow
                        anchors.centerIn: parent
                        spacing: 6
                        Label { anchors.verticalCenter: parent.verticalCenter; text: root.filterLabel(root.filter); size: Theme.tSub; weight: Theme.wMedium }
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "caret-down"; size: Theme.sp(Theme.glyphS); color: typeBtn.lit ? Theme.accent : Theme.textSecondary }
                    }
                    MouseArea {
                        id: typeArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: root.tip(typeBtn, containsMouse && root.mode !== "filter", "Filter by type", ["Ctrl", "Tab"])
                        onClicked: { root.tip(typeBtn, false); root.toggleMode("filter"); root.focusSearch(); }
                    }
                    Accessible.role: Accessible.ButtonDropDown
                    Accessible.name: "Filter by type, " + root.filterLabel(root.filter)
                    Accessible.description: "Ctrl+Tab cycles the types"
                    Accessible.expandable: true
                    Accessible.expanded: root.mode === "filter"
                    Accessible.onPressAction: { root.toggleMode("filter"); root.focusSearch(); }
                }
            }

            // ── Shelf of cards ───────────────────────────────────────────
            ListView {
                id: shelf
                Component.onCompleted: { root.listView = shelf; root.toStart = true; Qt.callLater(root.settleRows); }
                Component.onDestruction: if (root.listView === shelf) root.listView = null
                onCountChanged: Qt.callLater(root.settleRows)
                onWidthChanged: { root.toStart = true; Qt.callLater(root.settleRows); }
                anchors { left: parent.left; right: parent.right; top: head.bottom }
                leftMargin: 16
                rightMargin: 16
                height: root.cardH
                orientation: ListView.Horizontal
                spacing: 8
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                cacheBuffer: 600
                model: ScriptModel { values: root.rows; objectProp: "key" }
                delegate: ClipCard { panel: root }
                // Scrolling moves the shelf, not the selection (that was a
                // glide restarted on every touchpad tick: slow and rubbery).
                // A touchpad scrolls 1:1 on either axis; a wheel notch moves one
                // card, gliding to a target that more notches extend. Once it
                // stops, the selection follows if it scrolled out of view.
                function startX() { return originX - leftMargin; }
                function clampX(x) { return Math.max(startX(), Math.min(Math.max(startX(), originX + contentWidth + rightMargin - width), x)); }
                readonly property real keepIn: Math.max(leftMargin, shelfFade.reach)
                readonly property bool pointerOwns: wheelGlide.running || scrollSettle.running || moving
                function letGo() { wheelGlide.stop(); cancelFlick(); scrollSettle.stop(); }
                function showStart() {
                    letGo();
                    forceLayout();
                    if (count > 0 && !itemAtIndex(0)) positionViewAtBeginning();
                    contentX = startX();
                }
                function show(i) {
                    if (pointerOwns) { forceLayout(); contentX = clampX(contentX); return; }
                    forceLayout();
                    if (i < 0 || i >= count) { contentX = clampX(contentX); return; }
                    const lead = root.rows.slice(0, i).every(r => r.header);
                    if (!itemAtIndex(i)) { if (lead) positionViewAtBeginning(); else positionViewAtIndex(i, ListView.Contain); }
                    const it = itemAtIndex(i);
                    if (!it || width < it.width + 2 * keepIn) return;
                    contentX = ClipState.shelfX({ x: it.x, w: it.width, lead: lead },
                                                { at: contentX, width: width, keep: keepIn, start: startX(), end: originX + contentWidth + rightMargin - width });
                }
                property real wheelTo: 0
                property int lastDir: 0
                property real dragFrom: 0
                onMovementStarted: { wheelGlide.stop(); dragFrom = contentX; }
                onMovementEnded: { lastDir = contentX >= dragFrom ? 1 : -1; scrollSettle.restart(); }
                NumberAnimation { id: wheelGlide; target: shelf; property: "contentX"; duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                function scrollBy(d) {
                    wheelGlide.stop();
                    shelf.lastDir = d > 0 ? 1 : -1;
                    shelf.contentX = shelf.clampX(shelf.contentX + d);
                    scrollSettle.restart();
                }
                function notches(n) {
                    const step = (root.cardW + shelf.spacing) * n;
                    shelf.lastDir = step > 0 ? 1 : -1;
                    const from = wheelGlide.running ? shelf.wheelTo : shelf.contentX;
                    shelf.wheelTo = shelf.clampX(from + step);
                    wheelGlide.stop();
                    wheelGlide.to = shelf.wheelTo;
                    if (Theme.reduceMotion) shelf.contentX = shelf.wheelTo; else wheelGlide.start();
                    scrollSettle.restart();
                }
                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: event => {
                        const px = event.pixelDelta, ad = event.angleDelta;
                        if (px.x !== 0 || px.y !== 0) shelf.scrollBy(Math.abs(px.x) > Math.abs(px.y) ? -px.x : -px.y);
                        else {
                            const d = Math.abs(ad.x) > Math.abs(ad.y) ? ad.x : ad.y;
                            shelf.notches((d > 0 ? -1 : 1) * Math.max(1, Math.round(Math.abs(d) / 120)));
                        }
                        root.touched();
                        event.accepted = true;
                    }
                }
                Timer {
                    id: scrollSettle
                    interval: 180
                    onTriggered: {
                        if (shelf.moving || wheelGlide.running) { restart(); return; }
                        const cards = root.rows.map((r, j) => { const it = shelf.itemAtIndex(j); return it ? { x: it.x, w: it.width, header: !!r.header } : null; });
                        const j = ClipState.followScroll(cards, root.rows.findIndex(r => r.key === root.curKey),
                                                         { at: shelf.contentX, width: shelf.width, keep: shelf.keepIn }, shelf.lastDir);
                        if (j >= 0) root.selKey = root.rows[j].key;
                    }
                }
            }
            ScrollFade { id: shelfFade; flickable: shelf; horizontal: true }

            // Loading: the shelf's shape until cliphist answers.
            Row {
                visible: !root.historyLoaded
                anchors { left: shelf.left; top: shelf.top; leftMargin: 16; topMargin: 4 }
                spacing: 8
                Repeater {
                    model: 5
                    Column {
                        spacing: 10
                        Skeleton { width: root.cardW; height: 182; radius: Theme.r3 }
                        Skeleton { width: Theme.sp(130); height: Theme.sp(11) }
                        Skeleton { width: Theme.sp(80); height: Theme.sp(9) }
                    }
                }
            }
            // Empty / no results
            Column {
                id: emptyNote
                readonly property bool off: !root.dictation && !root.query && root.filter !== "pinned" && !Welcome.collecting("clipboard")
                visible: root.historyLoaded && root.entries.length === 0
                anchors.centerIn: shelf
                spacing: 6
                Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: root.query ? "magnifying-glass" : root.dictation ? "microphone" : "clipboard"
                    style: "duotone"
                    size: Theme.sp(Theme.glyphXL)
                    color: Theme.textTertiary
                }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.dictation && Clipboard.dictationState === "unavailable" ? "Couldn't read dictations"
                        : root.shots && Clipboard.shotState === "unavailable" ? "Couldn't read screenshots"
                        : root.query ? "No results" : root.dictation ? "No dictations yet"
                        : root.shots ? "No indexed screenshots yet"
                        : root.filter === "pinned" ? "No pins yet" : emptyNote.off ? "Clipboard history is off" : "Nothing here yet"
                    size: Theme.tCallout
                    weight: Theme.wSemibold
                    color: Theme.textSecondary
                }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: text !== ""
                    text: root.dictation ? "" : root.query ? `Nothing matches “${root.query}”.` : root.filter === "pinned" ? "Ctrl+P pins the selected card." : emptyNote.off ? "Kept on this computer only" : "Copy something and it lands here."
                    size: Theme.tSub
                    color: Theme.textTertiary
                }
                Item { width: 1; height: Theme.s2; visible: emptyNote.off || (root.dictation && Clipboard.dictationState === "unavailable") }
                Ui.Button {
                    visible: emptyNote.off
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: Theme.sp(30); size: Theme.tSub; kind: "primary"; text: "Turn on"
                    onClicked: Welcome.setCollecting("clipboard", true)
                }
                Ui.Button {
                    visible: root.dictation && Clipboard.dictationState === "unavailable"
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: Theme.sp(30); size: Theme.tSub; kind: "secondary"; text: "Retry"
                    onClicked: Clipboard.refreshDictation()
                }
            }

            // ── The selected card, in words ──────────────────────────────
            Item {
                id: detail
                anchors { left: parent.left; right: parent.right; top: shelf.bottom; bottom: foot.top; leftMargin: 20; rightMargin: 20 }
                Label {
                    id: detailTitle
                    anchors { left: parent.left; right: detailMeta.left; rightMargin: 16; verticalCenter: parent.verticalCenter }
                    elide: Text.ElideRight
                    textFormat: Text.StyledText
                    text: !root.entry ? ""
                        : root.entry.kind === "image" ? "Image"
                        : root.entry.secret && !root.revealed ? "Looks like a secret · Ctrl+H to show"
                        : Clipboard.marked(root.entry.preview.replace(/\s+/g, " ").slice(0, 200), root.current && root.current.m ? root.current.m.pos : [], Theme.yellow)
                    size: Theme.tCallout
                    weight: Theme.wMedium
                    font.family: root.entry && root.entry.kind === "code" ? Theme.fontMono : Theme.fontText
                }
                Label {
                    id: detailMeta
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    text: root.entry ? root.kindOf(root.entry) + "  ·  " + root.detailOf(root.entry, "") : ""
                    size: Theme.tSub
                    color: Theme.textTertiary
                }
            }

            // ── Naming a screenshot (⌃S) ─────────────────────────────────
            Rectangle {
                Keys.onEscapePressed: root.finishNaming(false)
                anchors { horizontalCenter: parent.horizontalCenter; bottom: foot.top; bottomMargin: 8 }
                width: Theme.sp(460); height: Theme.sp(40); radius: Theme.r2
                z: 21
                visible: opacity > 0.01
                opacity: root.naming ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.quickMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                color: Qt.rgba(0.11, 0.11, 0.13, 0.98)
                border.width: 1
                border.color: Qt.alpha(Theme.accent, 0.6)
                Icon { id: saveGlyph; x: 12; anchors.verticalCenter: parent.verticalCenter; name: "floppy-disk"; size: Theme.sp(Theme.glyphS); color: Theme.textSecondary }
                TextInput {
                    id: nameInput
                    Component.onCompleted: root.nameField = nameInput
                    anchors { left: saveGlyph.right; leftMargin: 10; right: ext.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    color: Theme.textPrimary
                    selectionColor: Qt.alpha(Theme.accent, 0.45)
                    font.family: Theme.fontText
                    font.pixelSize: Theme.sp(Theme.tBody)
                    renderType: Text.NativeRendering
                    cursorDelegate: SpringCaret {}
                    clip: true
                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { root.finishNaming(true); event.accepted = true; }
                        else if (event.key === Qt.Key_Escape) { root.finishNaming(false); event.accepted = true; }
                    }
                }
                Label { id: ext; anchors { right: nameActs.left; rightMargin: 10; verticalCenter: parent.verticalCenter } text: "." + (root.entry && root.entry.ext ? root.entry.ext : "png"); size: Theme.tBody; color: Theme.textTertiary }
                // The keys (↵ save, Esc) and the same two for the pointer.
                Row {
                    id: nameActs
                    anchors { right: parent.right; rightMargin: Theme.s1; verticalCenter: parent.verticalCenter }
                    spacing: Theme.s1
                    Ui.Button { height: Theme.sp(30); size: Theme.tSub; kind: "quiet"; text: "Cancel"; onClicked: root.finishNaming(false) }
                    Ui.Button { height: Theme.sp(30); size: Theme.tSub; kind: "primary"; text: "Save"; onClicked: root.finishNaming(true) }
                }
            }

            // ── Feedback ─────────────────────────────────────────────────
            Rectangle {
                anchors { horizontalCenter: parent.horizontalCenter; bottom: foot.top; bottomMargin: 8 }
                height: Theme.sp(30); radius: height / 2
                color: Qt.rgba(0.18, 0.18, 0.21, 0.98)
                border.width: 1
                border.color: root.confirmWipe ? Qt.alpha(Theme.red, 0.5) : Theme.edge(1)
                opacity: root.status ? 1 : 0
                visible: opacity > 0.01
                scale: root.status || Theme.reduceMotion ? 1 : 0.96
                z: 20
                Behavior on opacity { NumberAnimation { duration: root.status ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                Behavior on scale { NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                width: statusRow.implicitWidth + 28
                Row {
                    id: statusRow
                    anchors.centerIn: parent
                    spacing: Theme.s2
                    Label { id: statusLabel; anchors.verticalCenter: parent.verticalCenter; text: root.status; size: Theme.tSub; weight: Theme.wMedium; color: root.confirmWipe ? Theme.red : Theme.textPrimary }
                    // The pointer's way to what the line's key does.
                    Ui.Button {
                        visible: root.statusAct === "undo" || (root.statusAct === "wipe" && root.confirmWipe)
                        anchors.verticalCenter: parent.verticalCenter
                        height: Theme.sp(24); size: Theme.tSub
                        kind: root.statusAct === "wipe" ? "danger" : "quiet"
                        text: root.statusAct === "wipe" ? (root.dictation ? "Clear dictations" : "Clear history") : "Undo"
                        onClicked: { if (root.statusAct === "wipe") root.run("wipe"); else root.undoDelete(); root.focusSearch(); }
                    }
                }
            }

            // ── Footer: the primary action, everything else under ⌃K ──────
            Item {
                id: foot
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: root.footH
                Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 16; rightMargin: 16 } height: 1; color: Theme.wash(1) }
                Row {
                    x: 20
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 16
                    visible: root.entry !== null
                    FootHint {
                        act: "paste"
                        visible: !root.dictation || (root.entry && root.entry.hasClean)
                        spacing: 7
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "clipboard-text"; size: Theme.sp(Theme.glyphS); color: Theme.textSecondary }
                        Label { anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, Theme.sp(220)); elide: Text.ElideRight; text: root.shots ? "Annotate" : root.dictation ? "Paste cleaned" : Clipboard.targetName() ? "Paste to " + Clipboard.targetName() : "Paste"; size: Theme.tBody; weight: Theme.wMedium }
                        KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "↵" }
                    }
                    Rectangle { visible: !root.dictation || (root.entry && root.entry.hasClean && root.entry.hasRaw); width: 1; height: Theme.sp(16); anchors.verticalCenter: parent.verticalCenter; color: Theme.wash(2) }
                    FootHint {
                        act: "copy"
                        visible: !root.dictation || (root.entry && root.entry.hasRaw)
                        spacing: 6
                        Label { anchors.verticalCenter: parent.verticalCenter; text: root.shots ? "Copy image" : root.dictation ? "Paste raw" : "Copy"; size: Theme.tSub; color: Theme.textTertiary }
                        KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "Shift" }
                        KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "↵" }
                    }
                }
                FootHint {
                    act: "keys"
                    anchors { right: actionsBtn.left; rightMargin: 14; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "?" }
                }
                Rectangle {
                    id: actionsBtn
                    anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
                    height: Theme.sp(30); radius: Theme.r2
                    width: actRow.implicitWidth + 20
                    color: actArea.containsMouse || root.mode === "actions" ? Theme.pillHover : "transparent"
                    scale: actArea.pressed ? Theme.pressScale : 1
                    Behavior on scale { NumberAnimation { duration: actArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    Row {
                        id: actRow
                        anchors.centerIn: parent
                        spacing: 6
                        Label { anchors.verticalCenter: parent.verticalCenter; text: root.dictation && Clipboard.dictationBusy ? "Working…" : "Actions"; size: Theme.tSub; weight: Theme.wMedium; color: Theme.textSecondary }
                        KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "Ctrl" }
                        KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "K" }
                    }
                    MouseArea {
                        id: actArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: root.tip(actionsBtn, containsMouse && root.mode !== "actions", "Every action for this card")
                        onClicked: { root.tip(actionsBtn, false); root.toggleMode("actions"); root.focusSearch(); }
                    }
                    Accessible.role: Accessible.ButtonMenu
                    Accessible.name: "Actions"
                    Accessible.description: "Every action for this card. Control K"
                    Accessible.expandable: true
                    Accessible.expanded: root.mode === "actions"
                    Accessible.onPressAction: { root.toggleMode("actions"); root.focusSearch(); }
                }
            }

            // ── Overlays: each one's `open` comes from root.mode ───────────
            DatePicker {
                id: dates
                Component.onCompleted: root.datePicker = dates
                open: root.surf.datePicker
                onDismissed: root.leave("date")
                anchorItem: dateBtn
                counts: root.dayCounts
                from: root.fromMs
                to: root.toMs
                onPicked: (from, to, label) => { root.setDate(from, to, label); if (searchField) root.focusSearch(); }
            }
            // KeySheet and ActionMenu are shared with the assistant and close
            // themselves (any key, a click outside, a pick): a Binding writes
            // their `open` from the mode, and when one closes itself the mode
            // steps back, so the two never disagree.
            KeySheet {
                id: sheet
                Component.onCompleted: root.keySheet = sheet
                title: "Clipboard shortcuts"
                sections: root.keySections
            }
            Binding { target: sheet; property: "open"; value: root.surf.keySheet }
            Connections { target: sheet; function onOpenChanged() { if (!sheet.open) root.leave("keys"); } }
            Binding { target: actions; property: "open"; value: root.surf.actionMenu }
            Connections { target: actions; function onOpenChanged() { if (!actions.open) root.leave("actions"); } }
            Binding { target: types; property: "open"; value: root.surf.filterMenu }
            Connections { target: types; function onOpenChanged() { if (!types.open) root.leave("filter"); } }
            ActionMenu {
                id: actions
                Component.onCompleted: root.actionMenu = actions
                anchorItem: actionsBtn
                title: root.entry ? root.kindOf(root.entry) + " actions" : "Actions"
                items: root.actionItems
                onPicked: id => root.run(id)
            }
            ActionMenu {
                id: types
                Component.onCompleted: root.filterMenu = types
                anchorItem: typeBtn
                below: true
                menuW: 220
                title: "Show"
                items: root.filters.map(f => ({ id: f.id, label: f.label, glyph: f.glyph, keys: f.id === root.filter ? ["✓"] : [] }))
                onPicked: id => { root.filter = id; root.focusSearch(); }
            }
            Tips {
                id: tipLayer
                Component.onCompleted: root.tips = tipLayer
            }
        }
    }

    // ── Keys ─────────────────────────────────────────────────────────────
    // A key's name for routing (ClipState.route decides where it goes in the
    // current mode; the shelf's own keys are below).
    function chordOf(event) {
        const k = event.key, m = event.modifiers;
        const ctrl = m & Qt.ControlModifier, shift = m & Qt.ShiftModifier;
        const empty = !searchField || searchField.text === "";
        if ([Qt.Key_Control, Qt.Key_Shift, Qt.Key_Meta, Qt.Key_Super_L, Qt.Key_Super_R, Qt.Key_AltGr, Qt.Key_CapsLock].includes(k)) return "modifier";
        if (k === Qt.Key_Escape) return "escape";
        if (k === Qt.Key_F1 || (ctrl && k === Qt.Key_Slash)) return "help";
        if (k === Qt.Key_Question && !ctrl && empty) return "question";
        if (ctrl && k === Qt.Key_K) return "actions";
        if (ctrl && k === Qt.Key_D) return "date";
        if (ctrl && shift && k === Qt.Key_Backspace) return "wipe";
        if (k === Qt.Key_Space && shift && !ctrl && (empty || qlOpen)) return "read";
        if ((k === Qt.Key_Space && !ctrl && (empty || qlOpen)) || (ctrl && k === Qt.Key_Y)) return "look";
        return "other";
    }
    function key(event) {
        const k = event.key, m = event.modifiers;
        const ctrl = m & Qt.ControlModifier, shift = m & Qt.ShiftModifier, alt = m & Qt.AltModifier;
        const field = searchField;
        touched();
        if (k === Qt.Key_Alt) { altHeld = true; return; }
        // A held key is one press for anything that destroys: ⌃⇧⌫ asks to be
        // pressed again to clear the history, and the key's own repeat
        // (250 ms) answered for you; a held ⇧⌦ or ⌃X deleted a run of copies.
        if (event.isAutoRepeat && ((ctrl && shift && k === Qt.Key_Backspace) || (shift && k === Qt.Key_Delete) || (ctrl && k === Qt.Key_X))) {
            event.accepted = true;
            return;
        }
        if (field && field.inputMethodComposing) return;
        if (mode === "browse" && field && field.activeFocus && field.text !== "") {
            if (!alt && (k === Qt.Key_Left || k === Qt.Key_Right || k === Qt.Key_Home || k === Qt.Key_End
                         || (ctrl && (k === Qt.Key_A || k === Qt.Key_X || k === Qt.Key_Z)) || (shift && k === Qt.Key_Delete))) return;
            if (ctrl && k === Qt.Key_K) { toggleMode("actions"); event.accepted = true; return; }
            const edit = Readline.applyReadline(k, m, field.text, field.cursorPosition, field.selectionStart, field.selectionEnd);
            if (edit.handled) { field.text = edit.text; field.cursorPosition = edit.cursor; event.accepted = true; return; }
            if (ctrl && !shift && k === Qt.Key_E) return;
        }
        const c = chordOf(event);
        const r = ClipState.route(mode, c);
        if (r.mode !== undefined) setMode(r.mode);
        if (r.next === "ignore") return;
        if (r.next === "done") { event.accepted = true; return; }
        if (r.next === "overlay") {
            const o = mode === "actions" ? actionMenu : mode === "filter" ? filterMenu : mode === "date" ? datePicker : null;
            if (o) o.key(event);
            event.accepted = true;
            return;
        }
        // The shelf's own keys (Quick Look keeps them: ←→ browse inside it).
        if (c === "read") reading = !reading;           // on the shelf: opens Quick Look large
        else if (c === "look") run("quicklook");         // Quick Look open: closes it
        else if (c === "wipe") run("wipe");              // asks first; again within the window: clears
        else if (c === "escape") {
            const step = ClipState.escapeStep({ marks: markedCount, query: field ? field.text : "", filter: filter, date: !!(dateFrom || dateTo) });
            if (step === "marks") clearMarks();
            else if (step === "query") field.text = "";
            else if (step === "filter") filter = "all";
            else if (step === "date") setDate(0, 0, "");
            else Clipboard.open = false;
        }
        // ⌃Z: the last delete comes back; with nothing to undo, the search field's own undo.
        else if (ctrl && !shift && k === Qt.Key_Z) { if (!undoDelete()) return; }
        else if (alt && k === Qt.Key_Left) backToLast();
        else if (shift && (k === Qt.Key_Right || k === Qt.Key_Left) && !ctrl) {
            if (field && field.text !== "") return;
            const i = entries.findIndex(r => r.key === curKey);
            const j = Math.max(0, Math.min(entries.length - 1, i + (k === Qt.Key_Right ? 1 : -1)));
            if (i >= 0 && entries[j]) { mark(curKey, true); markRange(entries[j].key); }
        }
        else if (ctrl && k === Qt.Key_A && field && field.text === "") markAll();
        else if (qlOpen && quickLook && !ctrl && !alt && (k === Qt.Key_Up || k === Qt.Key_Down || k === Qt.Key_PageUp || k === Qt.Key_PageDown || k === Qt.Key_Home || k === Qt.Key_End))
            quickLook.scroll(k === Qt.Key_Up ? -56 : k === Qt.Key_Down ? 56 : k === Qt.Key_PageUp ? -0.85 : k === Qt.Key_PageDown ? 0.85 : k === Qt.Key_Home ? -Infinity : Infinity);
        // (⌃P is Pin: it was also "previous card" here, first, so pinning broke.)
        else if (k === Qt.Key_Right || k === Qt.Key_Down) move(1);
        else if (k === Qt.Key_Left || k === Qt.Key_Up) move(-1);
        else if (k === Qt.Key_PageDown) move(5);
        else if (k === Qt.Key_PageUp) move(-5);
        else if ((k === Qt.Key_Home || k === Qt.Key_End) && (ctrl || (field && field.text === ""))) move(k === Qt.Key_Home ? -1e6 : 1e6);
        else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && ctrl) run("open");
        else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && shift) run("copy");
        else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && !entry && emptyNote.off) Welcome.setCollecting("clipboard", true);
        else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && !entry && dictation && Clipboard.dictationState === "unavailable") Clipboard.refreshDictation();
        else if (k === Qt.Key_Return || k === Qt.Key_Enter) run("paste");
        else if (ctrl && shift && k === Qt.Key_E) run("nvim");
        else if (ctrl && k === Qt.Key_P) run("pin");
        else if (ctrl && k === Qt.Key_E) run("edit");
        else if (ctrl && k === Qt.Key_O) run("ocr");
        else if (ctrl && k === Qt.Key_S) run("save");
        else if (ctrl && k === Qt.Key_H) run("reveal");
        else if (ctrl && k === Qt.Key_R) { if (quickLook) quickLook.raw = !quickLook.raw; }
        else if ((shift && k === Qt.Key_Delete) || (ctrl && k === Qt.Key_X && field && !field.selectedText)) run("delete");
        else if (k === Qt.Key_Backspace && field && field.text === "" && filter !== "all") filter = "all";
        else if (Nav.tabCycle(k, m)) {
            const i = filters.findIndex(f => f.id === filter);
            filter = filters[Nav.cycleIndex(i, filters.length, Nav.tabCycle(k, m))].id;
        }
        else if (alt && k >= Qt.Key_1 && k <= Qt.Key_9) {
            const r = entries[k - Qt.Key_1];
            if (r) { selKey = r.key; run("paste"); }
        }
        else return;
        event.accepted = true;
    }

    // A footer hint is also its button: the pointer gets what the key does
    // (a wash under it while hovered, the hand cursor).
    component FootHint: Item {
        id: fh
        property string act
        default property alias content: inner.data
        property alias spacing: inner.spacing
        implicitWidth: inner.implicitWidth
        implicitHeight: inner.implicitHeight
        Rectangle {
            anchors { fill: parent; leftMargin: -Theme.s2; rightMargin: -Theme.s2; topMargin: -Theme.s1; bottomMargin: -Theme.s1 }
            radius: Theme.r1
            color: fhArea.containsMouse ? Theme.pill : "transparent"
            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
        }
        Row { id: inner; anchors.verticalCenter: parent.verticalCenter }
        MouseArea {
            id: fhArea
            anchors { fill: parent; leftMargin: -Theme.s2; rightMargin: -Theme.s2; topMargin: -Theme.s1; bottomMargin: -Theme.s1 }
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onContainsMouseChanged: if (fh.act === "keys") root.tip(fh, containsMouse, "Shortcuts", ["?"])
            onClicked: { if (fh.act === "keys") root.toggleMode("keys"); else root.run(fh.act); root.focusSearch(); }
            Accessible.role: Accessible.Button
            Accessible.name: ({ paste: root.dictation ? "Paste cleaned text" : "Paste", quicklook: "Quick Look",
                                copy: root.dictation ? "Paste raw text" : "Copy", keys: "Shortcuts" })[fh.act] || fh.act
            Accessible.onPressAction: { if (fh.act === "keys") root.toggleMode("keys"); else root.run(fh.act); }
        }
    }
}
