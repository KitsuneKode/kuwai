import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.config
import qs.services
import "../../../services/tileMarks.mjs" as Marks
import "../launcherModes.mjs" as Modes
import "launcherKeys.mjs" as LK

Item {
    id: hands
    required property var host
    required property var view
    required property var input
    readonly property var aliases: LK.aliasesOf(Settings.launcherAliases)
    readonly property bool choosing: assigning !== null
    readonly property var last: Island.launcherLast ? rowFor(Island.launcherLast) : null
    readonly property var numbered: numbers && !view.moving ? visibleRows() : []
    property var assigning: null
    property bool numbers: false
    property int searchAt: -1

    function reset() { assigning = null; numbers = false; searchAt = -1; }
    function visibleRows() {
        void view.contentY;
        const out = [];
        if (host.dockRow && host.query === "") return out;
        for (let i = 0; i < host.results.length && out.length < LK.NUMBERS; i++) {
            const item = host.isRow(host.results[i]) && host.results[i].kind !== "dock" ? view.itemAtIndex(i) : null;
            if (!item) continue;
            const middle = item.y + item.height / 2 - view.contentY;
            if (middle >= 0 && middle <= view.height) out.push(i);
        }
        return out;
    }
    function rowFor(target) {
        const t = LK.splitTarget(target);
        if (t.kind === "app") { const e = host.apps.find(a => a.id === t.id); return e ? { kind: "app", entry: e, name: e.name, sub: e.genericName || e.comment || "", icon: e.icon } : null; }
        if (t.kind === "action") { const a = host.actions.find(x => (x.was || x.name) === t.id && (!x.need || host.have[x.need])); return a ? { kind: "action", action: a, name: a.name, sub: a.sub, glyph: a.glyph, mark: a.mark, brand: a.brand } : null; }
        if (t.kind === "bind") return host.bindRows.find(r => r.aid === t.id) || null;
        if (t.kind !== "setting") return null;
        const jump = Modes.SETTINGS_JUMPS.find(j => j.page === t.id), page = SettingsIndex.sections.find(x => x.id === t.id);
        return jump ? host.jumpRow(jump) : page ? { kind: "setting", name: page.label, sub: "Settings", glyph: page.glyph, page: page.id } : null;
    }
    function chosenRow() {
        const r = host.results[host.current];
        return r && r.kind === "dock" ? r.items[Math.max(0, Math.min(host.dockSel, r.items.length - 1))] : r || null;
    }
    function note(r) {
        Island.launcherSearches = LK.remembered(Island.launcherSearches, host.query);
        const target = LK.targetOf(r);
        if (target) Island.launcherLast = target;
    }
    function assign(mode, r) {
        if (!r || !LK.targetOf(r)) return;
        const bind = KeyBinds.byAid[r.kind === "bind" ? r.aid : r.kind === "action" ? Marks.actionAid(r.action) : ""];
        if (mode === "keys" && bind) { Qt.callLater(() => Island.openShortcuts(bind.text)); return; }
        if (mode === "keys" && r.kind === "bind") return;
        assigning = { mode: mode, row: r };
    }
    function assigned(text) { assigning = null; if (text) host.say(text); host.focusField(); }
    function copyRow(r) {
        const c = LK.copyOf(r);
        if (!c.text) return;
        Quickshell.execDetached(["wl-copy", "--", c.text]);
        Moments.show({ kind: "copied", glyph: "copy", label: "Copied", value: c.what, ring: -1, tone: Theme.textPrimary }, Theme.copiedMs);
        host.say("Copied " + c.what);
        host.focusField();
    }
    function runBind(r, held) {
        if (r.fixed) { Qt.callLater(() => Island.openShortcuts(r.text)); return; }
        if (Modes.commitOf(r) === "hold" && !held) return;
        host.used("bind:" + r.aid);
        Island.close();
        KeyBinds.runBind(r.aid);
    }
    function another(r) {
        note(r);
        host.used(r.entry.id);
        Island.close();
        Apps.start(r.entry);
    }
    function inWorkspace(r, n) {
        if (!r || n < 0 || n > 9) return;
        if (r.kind === "app") {
            if (n) Hyprland.dispatch("kuwai.desktop(" + n + ")");
            else KeyBinds.runBind("SUPER+CTRL+DOWN");
            another(r);
        } else if (r.kind === "window" && n && focusWindow(r)) {
            Island.close();
            KeyBinds.runBind("SUPER+SHIFT+CODE:" + (9 + n));
        }
    }
    function windowAddress(r) {
        const addr = String(r && r.toplevel && r.toplevel.address || "").replace(/^0x/i, "");
        return /^[0-9a-fA-F]+$/.test(addr) ? addr : "";
    }
    function focusWindow(r) {
        const addr = windowAddress(r);
        if (addr) Hyprland.dispatch("hl.dsp.focus({window = 'address:0x" + addr + "'})");
        return addr !== "";
    }
    function closeWindow(r) {
        const addr = windowAddress(r);
        if (addr) Hyprland.dispatch("hl.dsp.window.close({ window = 'address:0x" + addr + "' })");
    }
    function recallSearch(d) {
        const past = Island.launcherSearches;
        const at = Math.max(-1, Math.min(past.length - 1, searchAt + d));
        if (at === searchAt) return;
        input.text = at < 0 ? "" : past[at];
        input.cursorPosition = input.text.length;
        searchAt = at;
    }
    function jumpSection(d) {
        if (!host.selectable) return;
        host.current = LK.sectionFrom(host.results, host.current, d);
        host.remember();
        host.reveal();
        if (host.current <= 1) view.positionViewAtBeginning();
    }
    function numberKey(digit) {
        const at = visibleRows()[digit - 1];
        numbers = false;
        if (at === undefined) return;
        host.current = at;
        if (Modes.commitOf(host.results[at]) !== "hold") host.run(host.results[at]);
    }
    function press(event) {
        const k = event.key, ctrl = event.modifiers & Qt.ControlModifier, alt = event.modifiers & Qt.AltModifier, shift = event.modifiers & Qt.ShiftModifier;
        const digit = LK.digitOf(k, event.nativeScanCode), enter = k === Qt.Key_Return || k === Qt.Key_Enter;
        if (k === Qt.Key_Alt) { numbers = !ctrl && !shift && host.mode !== "vault" && !host.pickerMode; return true; }
        if (numbers && !alt) numbers = false;
        if (host.mode === "vault") return false;
        if (alt && !ctrl && digit > 0 && !host.pickerMode) { if (!event.isAutoRepeat) numberKey(digit); return true; }
        if (!ctrl && !alt && host.current === host.firstRow && Island.launcherSearches.length) {
            if (k === Qt.Key_Up && (searchAt >= 0 || host.query === "")) { recallSearch(1); return true; }
            if (k === Qt.Key_Down && searchAt >= 0) { recallSearch(-1); return true; }
        }
        if (!ctrl || alt) return false;
        if (!shift && (k === Qt.Key_Up || k === Qt.Key_Down)) { jumpSection(k === Qt.Key_Down ? 1 : -1); return true; }
        return event.isAutoRepeat ? false : shift ? pressShifted(k) : pressHeld(k, digit, enter);
    }
    function pressHeld(k, digit, enter) {
        const r = chosenRow(), kind = r ? r.kind : "";
        if (digit >= 0) inWorkspace(r, digit);
        else if (k === Qt.Key_C && input.selectedText === "") copyRow(r);
        else if (k === Qt.Key_R) { if (last) host.run(last); }
        else if (enter && kind === "worktree") host.openProject(r);
        else if (enter && kind === "app") another(r);
        else if (enter && kind === "calc") host.pinCalc(r);
        else return false;
        return true;
    }
    function pressShifted(k) {
        const r = chosenRow(), kind = r ? r.kind : "";
        if (k === Qt.Key_P && kind === "app") host.togglePin(r.entry);
        else if (k === Qt.Key_A) assign("alias", r);
        else if (k === Qt.Key_K) assign("keys", r);
        else if (k === Qt.Key_W && kind === "window") closeWindow(r);
        else return false;
        return true;
    }

    Loader {
        id: card
        active: hands.choosing
        anchors.fill: parent
        sourceComponent: LauncherAssign {
            row: hands.assigning.row
            pending: hands.assigning.pending || null
            mode: hands.assigning.mode
            onClosed: text => Qt.callLater(hands.assigned, text)
        }
    }
    readonly property var hints: card.item ? card.item.hints : null
    readonly property var menu: LauncherMenu { host: hands.host }
}
