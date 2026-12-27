import QtQuick
import qs.config
import qs.components
import qs.services
import "blocks.mjs" as B
import "../../services/links.mjs" as Links

FocusScope {
    id: ed
    FocusRing { gap: -Theme.focusRingW }

    property bool ready: false
    property string name: ""
    property var keys: null
    property var highlighter: null
    signal changed()

    property var rows: [{ raw: "", eol: "" }]
    property int cur: 0
    property int anchorRow: -1
    property int focusRow: -1
    readonly property bool blockSel: anchorRow >= 0
    readonly property int selLow: Math.min(anchorRow, focusRow)
    readonly property int selHigh: Math.max(anchorRow, focusRow)
    readonly property bool editing: ready && !blockSel
    property var goal: null
    property real stickyX: -1
    property Item live: null
    property var slash: null
    property int slashPick: 0
    readonly property var slashItems: slash ? B.menu(slash.query) : []
    property int tasksAll: 0
    property int tasksDone: 0
    property bool empty: true
    property bool owned: false
    property var past: []
    property var future: []
    property int typingRow: -1
    property real typingAt: 0
    readonly property Item content: list.contentItem
    readonly property ListView view: list
    readonly property var ink: ({ link: css(Theme.accent), code: css(Theme.wash(2)), mono: Theme.fontMono, faint: css(Theme.textTertiary) })

    function css(c) {
        return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + c.a.toFixed(3) + ")";
    }
    function keyOf(r) { return r.eol + "|" + r.raw; }
    function leadOf(i) { return B.classify(rows[i].raw).lead; }

    function show(text, keep) {
        const next = B.parse(text);
        closeSlash();
        if (keep && model.count === rows.length) {
            const d = B.diff(rows.map(keyOf), next.map(keyOf));
            if (d.remove || d.insert.length) splice(d.at, d.remove, next.slice(d.at, d.at + d.insert.length));
            if (cur >= rows.length) place(rows.length - 1, 0, { focus: false });
            return;
        }
        anchorRow = -1;
        focusRow = -1;
        past = [];
        future = [];
        typingRow = -1;
        rows = next;
        owned = true;
        cur = 0;
        goal = { row: 0, pos: 0 };
        model.clear();
        model.append(next.map(r => ({ raw: r.raw })));
        list.currentIndex = 0;
        list.positionViewAtBeginning();
        recount();
    }
    function text() { return B.serialise(rows); }

    function recount() {
        const c = B.count(rows);
        tasksAll = c.all;
        tasksDone = c.done;
        empty = rows.length === 1 && rows[0].raw === "";
    }
    function tally(out, inn) {
        let all = 0, done = 0;
        for (const r of out) { const k = B.task(r.raw); if (k) { all--; if (k === 2) done--; } }
        for (const r of inn) { const k = B.task(r.raw); if (k) { all++; if (k === 2) done++; } }
        if (all) tasksAll += all;
        if (done) tasksDone += done;
    }
    function touched() {
        empty = rows.length === 1 && rows[0].raw === "";
        Qt.callLater(ed.publish);
    }
    function publish() { changed(); }

    function remember(row, typing) {
        const now = Date.now();
        future = [];
        if (typing && row === typingRow && now - typingAt < 1000) { typingAt = now; return; }
        typingRow = typing ? row : -1;
        typingAt = now;
        owned = false;
        past.push({ rows: rows, row: cur, pos: caret() });
        if (past.length > 100) past.shift();
    }
    function snap() {
        owned = false;
        return { rows: rows, row: cur, pos: caret() };
    }
    function undo() {
        if (!past.length) return;
        const s = past.pop();
        future.push(snap());
        restore(s);
    }
    function redo() {
        if (!future.length) return;
        const s = future.pop();
        past.push(snap());
        restore(s);
    }
    function restore(s) {
        typingRow = -1;
        const d = B.diff(rows, s.rows);
        splice(d.at, d.remove, d.insert);
        place(s.row, s.pos);
    }

    function setRow(i, raw) {
        if (rows[i].raw === raw) return;
        const row = { raw: raw, eol: rows[i].eol };
        tally([rows[i]], [row]);
        if (!owned) { rows = rows.slice(); owned = true; }
        rows[i] = row;
        model.setProperty(i, "raw", raw);
        touched();
    }
    function splice(at, remove, items) {
        const near = rows[Math.min(at, rows.length - 1)] || { eol: "" };
        const made = items.map(r => typeof r === "string" ? { raw: r, eol: near.eol } : r);
        const before = rows;
        const next = before.slice();
        next.splice(at, remove, ...made);
        let fill = [];
        if (!next.length) { fill = [{ raw: "", eol: "" }]; next.push(fill[0]); }
        const put = made.concat(fill);
        tally(before.slice(at, at + remove), put);
        rows = next;
        owned = true;
        const common = Math.min(remove, put.length);
        for (let k = 0; k < common; k++)
            if (before[at + k].raw !== put[k].raw) model.setProperty(at + k, "raw", put[k].raw);
        if (remove > common) model.remove(at + common, remove - common);
        else if (put.length > common) model.insert(at + common, put.slice(common).map(r => ({ raw: r.raw })));
        if (cur >= rows.length) cur = rows.length - 1;
        touched();
    }

    function caret() {
        if (!live || cur >= rows.length) return 0;
        return leadOf(cur) + live.cursorPosition;
    }
    function seal(row) {
        if (row < 0 || row >= rows.length - 1) return;
        const raw = rows[row].raw;
        const out = B.sealed(raw);
        if (out !== raw) setRow(row, out);
    }
    function leave(row) {
        if (row >= rows.length - 1) {
            remember(row, false);
            splice(rows.length, 0, [""]);
        }
        place(row + 1, 0);
    }
    function place(row, pos, extra) {
        const r = Math.max(0, Math.min(rows.length - 1, row));
        if (r !== cur && ready) seal(cur);
        anchorRow = -1;
        focusRow = -1;
        closeSlash();
        goal = Object.assign({ row: r, pos: pos === undefined ? 0 : pos, focus: true }, extra || {});
        list.positionViewAtIndex(r, ListView.Contain);
        if (r === cur && live && editing) apply(live);
        else {
            cur = r;
            list.currentIndex = r;
        }
    }
    function adopt(row, input) {
        if (row !== cur) return;
        live = input;
        const raw = rows[row].raw;
        const want = raw.slice(B.classify(raw).lead);
        input.quiet = true;
        input.text = want;
        input.base = input.text;
        input.source = want;
        input.quiet = false;
        apply(input);
    }
    function sync(row, input) {
        if (row !== cur || input !== live) return;
        const raw = rows[row].raw;
        const want = raw.slice(B.classify(raw).lead);
        if (input.source !== want) {
            const at = input.cursorPosition;
            input.quiet = true;
            input.text = want;
            input.base = input.text;
            input.source = want;
            input.cursorPosition = Math.min(at, input.length);
            input.quiet = false;
        }
        apply(input);
    }
    function apply(input) {
        const g = goal;
        if (!g || g.row !== cur || input !== live) return;
        goal = null;
        const lead = leadOf(cur);
        const clamp = v => Math.max(0, Math.min(input.length, v));
        input.quiet = true;
        if (g.edge !== undefined) {
            const lx = input.mapFromItem(list.contentItem, g.x, 0).x;
            input.cursorPosition = input.positionAt(lx, g.edge < 0 ? input.height - 1 : 1);
        } else if (g.to !== undefined) {
            input.select(clamp(g.pos - lead), clamp(g.to - lead));
        } else {
            input.cursorPosition = clamp(g.pos - lead);
        }
        input.quiet = false;
        if (g.focus) input.forceActiveFocus();
        if (g.paste) input.paste();
    }
    function focusCaret() {
        if (blockSel) { sink.forceActiveFocus(); return; }
        if (live && ready) { live.forceActiveFocus(); return; }
        goal = Object.assign({ row: cur, pos: 0 }, goal && goal.row === cur ? goal : {}, { focus: true });
        list.currentIndex = cur;
    }
    onReadyChanged: {
        if (!ready) { if (live && !goal) goal = { row: cur, pos: caret() }; }
        else if (live && goal) apply(live);
    }
    function reveal(input) {
        if (input !== live || !input.activeFocus) return;
        const r = input.mapToItem(list.contentItem, input.cursorRectangle.x, input.cursorRectangle.y);
        const h = input.cursorRectangle.height;
        if (r.y < list.contentY + Theme.s2) list.contentY = Math.max(list.originY, r.y - Theme.s2);
        else if (r.y + h > list.contentY + list.height - Theme.s2)
            list.contentY = Math.max(list.originY, Math.min(r.y + h + Theme.s2 - list.height, list.originY + list.contentHeight - list.height));
    }

    function typed(row, input) {
        if (row !== cur || input !== live || !ready) return;
        const old = rows[row];
        const info = B.classify(old.raw);
        const now = input.text;
        const wrote = now.length === input.base.length + 1 && now[input.cursorPosition - 1] === "/" ? "/" : "";
        let raw = old.raw.slice(0, info.lead) + B.patch(old.raw.slice(info.lead), input.base, now);
        input.base = now;
        let at = info.lead + input.cursorPosition;
        const cut = B.shortcut(raw, at);
        if (cut) { raw = cut.raw; at = cut.caret; }
        stickyX = -1;
        const next = B.classify(raw);
        const regroup = raw.indexOf("\n") >= 0 && (!B.multiline(next.kind) || next.kind === "code") ? B.parse(raw) : null;
        if (regroup && (regroup.length > 1 || !B.multiline(next.kind))) {
            remember(row, false);
            const parts = regroup.map(p => ({ raw: p.raw, eol: p.eol || old.eol }));
            let k = 0;
            while (k < parts.length - 1 && at > parts[k].raw.length) { at -= parts[k].raw.length + 1; k++; }
            const lastOverall = row === rows.length - 1;
            for (let q = 0; q < parts.length; q++)
                if (q !== k && !(lastOverall && q === parts.length - 1)) parts[q] = { raw: B.sealed(parts[q].raw), eol: parts[q].eol };
            splice(row, 1, parts);
            place(row + k, at);
            return;
        }
        remember(row, true);
        if (next.lead === info.lead && !cut) input.source = raw.slice(next.lead);
        else goal = { row: row, pos: at, focus: true };
        setRow(row, raw);
        if (goal) sync(row, input);
        follow(row, input, wrote);
    }
    function moved(row, input) {
        if (slash) follow(row, input, "");
    }

    function follow(row, input, wrote) {
        if (B.multiline(B.classify(rows[row].raw).kind)) { closeSlash(); return; }
        const s = B.slashAt(input.text, input.cursorPosition);
        if (!slash) {
            if (s && s.query === "" && wrote === "/") { slash = { row: row, at: s.at, query: "" }; slashPick = 0; }
            return;
        }
        if (!s || s.at !== slash.at || row !== slash.row || !B.menu(s.query).length) { closeSlash(); return; }
        if (s.query !== slash.query) { slash = { row: row, at: s.at, query: s.query }; slashPick = 0; }
    }
    function openSlash() {
        if (!live) return;
        const s = B.slashAt(live.text, live.cursorPosition);
        if (s) { slash = { row: cur, at: s.at, query: s.query }; slashPick = 0; }
    }
    function closeSlash() { if (slash) slash = null; }
    function pickSlash(kind) {
        const s = slash;
        if (!s || !live || s.row !== cur) return;
        closeSlash();
        remember(cur, false);
        const raw = rows[cur].raw;
        const lead = B.classify(raw).lead;
        const end = lead + live.cursorPosition;
        const trimmed = raw.slice(0, lead + s.at) + raw.slice(end);
        const c = B.convert(trimmed, kind, lead + s.at);
        if (c.rest !== null) {
            splice(cur, 1, [c.raw, c.rest]);
            place(cur + 1, 0);
        } else {
            setRow(cur, c.raw);
            place(cur, c.caret);
        }
    }
    function slashKey(e) {
        const items = slashItems;
        if (e.key === Qt.Key_Escape) { closeSlash(); return true; }
        if (!items.length) return false;
        if (e.key === Qt.Key_Up) { slashPick = (slashPick - 1 + items.length) % items.length; return true; }
        if (e.key === Qt.Key_Down) { slashPick = (slashPick + 1) % items.length; return true; }
        if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Tab) { pickSlash(items[Math.min(slashPick, items.length - 1)].kind); return true; }
        return false;
    }

    function keyIn(row, input, e) {
        if (input.inputMethodComposing) return false;
        const ctrl = (e.modifiers & Qt.ControlModifier) !== 0;
        const shift = (e.modifiers & Qt.ShiftModifier) !== 0;
        const alt = (e.modifiers & Qt.AltModifier) !== 0;
        if (slash && slashKey(e)) return true;
        if (e.key === Qt.Key_Escape && !ctrl && !alt && !shift && B.classify(rows[row].raw).kind === "code") { leave(row); return true; }
        if (keys && keys(e)) return true;
        const k = e.key;
        const picked = input.selectionStart !== input.selectionEnd;
        if (k !== Qt.Key_Up && k !== Qt.Key_Down) stickyX = -1;
        if (ctrl && k === Qt.Key_Z) { if (shift) redo(); else undo(); return true; }
        if (ctrl && k === Qt.Key_Y) { redo(); return true; }
        if (ctrl && k === Qt.Key_A) {
            if (input.length === 0 || input.selectedText.length === input.length) span(0, rows.length - 1);
            else input.selectAll();
            return true;
        }
        if (ctrl && k === Qt.Key_B) { wrap(input, "**"); return true; }
        if (ctrl && k === Qt.Key_I) { wrap(input, "*"); return true; }
        if (ctrl && k === Qt.Key_Home) { place(0, 0); return true; }
        if (ctrl && k === Qt.Key_End) { place(rows.length - 1, rows[rows.length - 1].raw.length); return true; }
        if ((k === Qt.Key_Return || k === Qt.Key_Enter) && !ctrl && !alt) return enter(row, input, shift);
        if (k === Qt.Key_Backspace && !picked && input.cursorPosition === 0) return backspace(row);
        if (k === Qt.Key_Delete && !picked && input.cursorPosition === input.length) return forward(row);
        if (k === Qt.Key_Tab || k === Qt.Key_Backtab) return tab(row, input, k === Qt.Key_Backtab || shift);
        if ((k === Qt.Key_Up || k === Qt.Key_Down) && !ctrl && !alt) return vertical(row, input, k === Qt.Key_Up ? -1 : 1, shift);
        if (k === Qt.Key_Left && !shift && !picked && input.cursorPosition === 0 && row > 0) { place(row - 1, rows[row - 1].raw.length); return true; }
        if (k === Qt.Key_Right && !shift && !picked && input.cursorPosition === input.length && row < rows.length - 1) { place(row + 1, 0); return true; }
        if (k === Qt.Key_Right && !shift && !picked && input.cursorPosition === input.length && B.multiline(B.classify(rows[row].raw).kind)) { leave(row); return true; }
        if ((k === Qt.Key_PageUp || k === Qt.Key_PageDown) && !shift) return page(k === Qt.Key_PageUp ? -1 : 1);
        return false;
    }
    function wrap(input, mark) {
        const a = input.selectionStart, b = input.selectionEnd;
        if (a === b) { input.insert(a, mark + mark); input.cursorPosition = a + mark.length; return; }
        const t = input.selectedText;
        input.remove(a, b);
        input.insert(a, mark + t + mark);
        input.select(a + mark.length, a + mark.length + t.length);
    }
    function enter(row, input, shift) {
        if (input.selectionStart !== input.selectionEnd) input.remove(input.selectionStart, input.selectionEnd);
        const raw = rows[row].raw;
        const info = B.classify(raw);
        const at = info.lead + input.cursorPosition;
        if (B.multiline(info.kind)) {
            if (info.closed && at >= raw.length) {
                remember(row, false);
                splice(row + 1, 0, [""]);
                place(row + 1, 0);
                return true;
            }
            const r = B.split(raw, at);
            if (!r) return false;
            remember(row, false);
            splice(row, 1, r.rows);
            place(row + r.row, r.caret);
            return true;
        }
        const r = shift ? { rows: [raw.slice(0, at), raw.slice(at)], row: 1, caret: 0 } : B.split(raw, at);
        if (!r) return false;
        remember(row, false);
        splice(row, 1, r.rows);
        place(row + r.row, r.caret);
        return true;
    }
    function backspace(row) {
        const raw = rows[row].raw;
        const info = B.classify(raw);
        if (B.isList(info.kind)) {
            remember(row, false);
            const out = info.indent ? B.outdent(raw) : raw.slice(info.lead);
            setRow(row, out);
            place(row, B.classify(out).lead);
            return true;
        }
        if (row === 0) return true;
        const prev = rows[row - 1];
        const p = B.classify(prev.raw);
        remember(row, false);
        if (p.kind === "divider") { splice(row - 1, 1, []); place(row - 1, 0); return true; }
        if (B.multiline(p.kind) || B.multiline(info.kind)) {
            if (raw === "") splice(row, 1, []);
            place(row - 1, prev.raw.length);
            return true;
        }
        splice(row - 1, 2, [{ raw: prev.raw + raw, eol: prev.eol }]);
        place(row - 1, prev.raw.length);
        return true;
    }
    function forward(row) {
        if (row >= rows.length - 1) return true;
        const here = rows[row];
        const next = rows[row + 1];
        const n = B.classify(next.raw);
        remember(row, false);
        if (n.kind === "divider") { splice(row + 1, 1, []); place(row, here.raw.length); return true; }
        if (B.multiline(n.kind) || B.multiline(B.classify(here.raw).kind)) {
            if (here.raw === "") { splice(row, 1, []); place(row, 0); }
            return true;
        }
        splice(row, 2, [{ raw: here.raw + B.contentOf(next.raw), eol: here.eol }]);
        place(row, here.raw.length);
        return true;
    }
    function tab(row, input, back) {
        const raw = rows[row].raw;
        const info = B.classify(raw);
        if (info.kind === "code") {
            const lead = info.lead;
            const a = lead + input.selectionStart, b = lead + input.selectionEnd;
            if (!back && a === b) { input.insert(input.cursorPosition, B.tabUnit(raw)); return true; }
            const out = B.codeTab(raw, a, b, back);
            if (out.raw === raw) return true;
            remember(row, false);
            setRow(row, out.raw);
            place(row, out.a, a === b ? {} : { to: out.b });
            return true;
        }
        if (!B.isList(info.kind)) return true;
        const out = back ? B.outdent(raw) : B.indent(raw);
        if (out === raw) return true;
        const off = input.cursorPosition;
        remember(row, false);
        setRow(row, out);
        place(row, B.classify(out).lead + off);
        return true;
    }
    function vertical(row, input, dir, shift) {
        const r = input.cursorRectangle;
        const first = input.positionToRectangle(0);
        const last = input.positionToRectangle(input.length);
        const edge = dir < 0 ? r.y <= first.y + 1 : r.y >= last.y - 1;
        if (!edge) return false;
        const to = row + dir;
        if (shift) {
            if (to >= 0 && to < rows.length) span(row, to);
            return true;
        }
        if (to < 0) { input.cursorPosition = 0; return true; }
        if (to >= rows.length && B.multiline(B.classify(rows[row].raw).kind)) { leave(row); return true; }
        if (to >= rows.length) { input.cursorPosition = input.length; return true; }
        if (stickyX < 0) stickyX = input.mapToItem(list.contentItem, r.x, 0).x;
        place(to, 0, { edge: dir, x: stickyX });
        return true;
    }
    function page(dir) {
        const y = list.contentY + (dir < 0 ? -list.height : list.height * 2 - Theme.s5);
        place(rowAt(Math.max(list.originY, y)), 0);
        return true;
    }

    function rowAt(y) {
        const i = list.indexAt(Theme.s4, Math.max(list.contentY, Math.min(list.contentY + list.height - 1, y)));
        if (i >= 0) return i;
        return y < list.originY + Theme.s2 ? 0 : rows.length - 1;
    }
    function pointed(row, pos, drag) {
        if (row !== cur || !live) return;
        if (!live.activeFocus) live.forceActiveFocus();
        stickyX = -1;
        if (drag) live.moveCursorSelection(pos, TextEdit.SelectCharacters);
        else live.cursorPosition = pos;
    }
    function span(a, b) {
        closeSlash();
        const from = Math.max(0, Math.min(rows.length - 1, a));
        const to = Math.max(0, Math.min(rows.length - 1, b));
        if (anchorRow !== from || focusRow !== to) { anchorRow = from; focusRow = to; }
        list.positionViewAtIndex(to, ListView.Contain);
        sink.forceActiveFocus();
    }
    function extend(row) {
        if (blockSel) { focusRow = Math.max(0, Math.min(rows.length - 1, row)); sink.forceActiveFocus(); }
        else span(cur, row);
    }
    function toggle(row) {
        const raw = rows[row].raw;
        const out = B.toggle(raw);
        if (out === raw) return;
        remember(row, false);
        setRow(row, out);
    }
    function checklist() {
        if (!ready || blockSel) return;
        const raw = rows[cur].raw;
        const info = B.classify(raw);
        if (B.multiline(info.kind)) return;
        const off = live ? live.cursorPosition : 0;
        const out = B.checklist(raw);
        remember(cur, false);
        setRow(cur, out);
        place(cur, B.classify(out).lead + off);
    }
    function followLink(link) {
        if (Links.safeLink(link)) Apps.open(String(link).trim());
    }
    function tapEnd() {
        if (!ready) return;
        const last = rows.length - 1;
        if (B.multiline(B.classify(rows[last].raw).kind)) { leave(last); return; }
        place(last, rows[last].raw.length);
    }

    property Item dragFrom: null
    property real dragY: 0
    readonly property real edgeBand: Theme.s5
    function dragged(block, y) {
        dragFrom = block;
        dragY = y;
        edgeScroll.running = y < edgeBand || y > height - edgeBand;
    }
    function dropped() {
        dragFrom = null;
        edgeScroll.running = false;
    }
    function edgeStep() {
        const over = dragY < edgeBand ? dragY - edgeBand : dragY > height - edgeBand ? dragY - height + edgeBand : 0;
        if (!over || !dragFrom || !dragFrom.pressing) { dropped(); return; }
        const top = list.originY, bottom = Math.max(top, list.originY + list.contentHeight - list.height);
        const step = Math.max(-Theme.s5, Math.min(Theme.s5, over / 2));
        const y = Math.max(top, Math.min(bottom, list.contentY + step));
        if (y === list.contentY) return;
        list.contentY = y;
        const p = mapToItem(list.contentItem, 0, Math.max(0, Math.min(height - 1, dragY)));
        const to = rowAt(p.y);
        if (to < 0) return;
        if (to !== dragFrom.index || blockSel) span(dragFrom.index, to);
    }
    Timer {
        id: edgeScroll
        interval: 16
        repeat: true
        onTriggered: ed.edgeStep()
    }

    function blockKey(e) {
        const ctrl = (e.modifiers & Qt.ControlModifier) !== 0;
        const shift = (e.modifiers & Qt.ShiftModifier) !== 0;
        const alt = (e.modifiers & Qt.AltModifier) !== 0;
        const k = e.key;
        if (!blockSel) {
            if (keys && keys(e)) return true;
            focusCaret();
            if (live && ready && !ctrl && !alt && e.text.length > 0 && e.text.charCodeAt(0) >= 32 && e.text !== "\u007f") {
                live.insert(live.cursorPosition, e.text);
                return true;
            }
            return false;
        }
        if (k === Qt.Key_Escape) { place(focusRow, rows[focusRow].raw.length); return true; }
        if ((k === Qt.Key_Up || k === Qt.Key_Down) && !ctrl && !alt) {
            const d = k === Qt.Key_Up ? -1 : 1;
            if (shift) extend(focusRow + d);
            else if (d < 0) place(selLow, 0);
            else place(selHigh, rows[selHigh].raw.length);
            return true;
        }
        if (k === Qt.Key_Backspace || k === Qt.Key_Delete) { clearRows("", false); return true; }
        if (ctrl && k === Qt.Key_C) { copyRows(); return true; }
        if (ctrl && k === Qt.Key_X) { copyRows(); clearRows("", false); return true; }
        if (ctrl && k === Qt.Key_V) { clearRows("", true); return true; }
        if (ctrl && k === Qt.Key_A) { span(0, rows.length - 1); return true; }
        if (ctrl && k === Qt.Key_Z) { if (shift) redo(); else undo(); return true; }
        if (ctrl && k === Qt.Key_Y) { redo(); return true; }
        if (k === Qt.Key_Tab || k === Qt.Key_Backtab) { shiftRows(k === Qt.Key_Backtab || shift); return true; }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { place(focusRow, rows[focusRow].raw.length); return true; }
        if (keys && keys(e)) return true;
        if (!ctrl && !alt && e.text && e.text.length > 0 && e.text >= " ") { clearRows(e.text, false); return true; }
        return true;
    }
    function copyRows() {
        Clipboard.copyText(B.serialise(rows.slice(selLow, selHigh + 1)));
    }
    function clearRows(text, paste) {
        const lo = selLow, hi = selHigh;
        remember(-1, false);
        anchorRow = -1;
        focusRow = -1;
        splice(lo, hi - lo + 1, [text]);
        place(lo, text.length, { paste: paste });
    }
    function shiftRows(back) {
        const lo = selLow, hi = selHigh;
        const out = rows.slice(lo, hi + 1).map(r => ({ raw: back ? B.outdent(r.raw) : B.indent(r.raw), eol: r.eol }));
        if (out.every((r, k) => r.raw === rows[lo + k].raw)) return;
        remember(-1, false);
        splice(lo, out.length, out);
        anchorRow = lo === selLow && anchorRow <= focusRow ? lo : hi;
    }

    ListModel { id: model }

    Item {
        id: sink
        focus: true
        Keys.onPressed: e => { if (ed.blockKey(e)) e.accepted = true; }
    }

    ListView {
        id: list
        anchors.fill: parent
        clip: true
        model: model
        reuseItems: true
        keyNavigationEnabled: false
        highlightFollowsCurrentItem: false
        boundsBehavior: Flickable.StopAtBounds
        delegate: NoteBlock { host: ed }
        footer: Item { width: list.width; height: Theme.s5 }
        TapHandler { onTapped: ed.tapEnd() }
        Accessible.role: Accessible.List
        Accessible.name: ed.name
        Accessible.onPressAction: ed.tapEnd()
    }
    ScrollFade { flickable: list }
    ScrollHint { flickable: list; anchors { right: list.right; top: list.top; bottom: list.bottom } }

    Label {
        visible: ed.ready && ed.empty
        width: parent.width - Theme.s3
        wrapMode: Text.Wrap
        text: "Start typing, or type / for headings, lists and checklists. It saves as plain Markdown."
        size: Theme.tCallout
        color: Theme.textTertiary
    }

    SlashMenu {
        id: menu
        host: ed
        bounds: ed
        anchorItem: ed.live
        scroll: list.contentY
    }
}
