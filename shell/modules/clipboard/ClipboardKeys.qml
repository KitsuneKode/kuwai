import QtQuick
import qs.services
import "../../services/clipstate.mjs" as ClipState
import "../../services/keynav.mjs" as Nav
import "../../services/readline.mjs" as Readline

QtObject {
    required property var panel
    readonly property var sections: panel.dictation ? [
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
            { k: ["Ctrl", "C"], t: "Copy selection" },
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
            { k: ["Ctrl", "O"], t: "Detect text (OCR)" },
            { k: ["Ctrl", "Shift", "C"], t: "Copy all detected text" },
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
    function chordOf(event) {
        const k = event.key, m = event.modifiers;
        const ctrl = m & Qt.ControlModifier, shift = m & Qt.ShiftModifier;
        const empty = !panel.searchField || panel.searchField.text === "";
        if ([Qt.Key_Control, Qt.Key_Shift, Qt.Key_Meta, Qt.Key_Super_L, Qt.Key_Super_R, Qt.Key_AltGr, Qt.Key_CapsLock].includes(k)) return "modifier";
        if (k === Qt.Key_Escape) return "escape";
        if (k === Qt.Key_F1 || (ctrl && k === Qt.Key_Slash)) return "help";
        if (k === Qt.Key_Question && !ctrl && empty) return "question";
        if (ctrl && k === Qt.Key_K) return "actions";
        if (ctrl && k === Qt.Key_D) return "date";
        if (ctrl && shift && k === Qt.Key_Backspace) return "wipe";
        if (k === Qt.Key_Space && shift && !ctrl && (empty || panel.qlOpen)) return "read";
        if ((k === Qt.Key_Space && !ctrl && (empty || panel.qlOpen)) || (ctrl && k === Qt.Key_Y)) return "look";
        return "other";
    }
    function key(event) {
        const k = event.key, m = event.modifiers;
        const ctrl = m & Qt.ControlModifier, shift = m & Qt.ShiftModifier, alt = m & Qt.AltModifier;
        const field = panel.searchField;
        panel.touched();
        if (k === Qt.Key_Alt) { panel.altHeld = true; return; }
        if (event.isAutoRepeat && ((ctrl && shift && k === Qt.Key_Backspace) || (shift && k === Qt.Key_Delete) || (ctrl && k === Qt.Key_X))) {
            event.accepted = true;
            return;
        }
        if (panel.qlOpen && panel.quickLook) {
            const look = panel.quickLook;
            if (k === Qt.Key_Escape && look.finding) {
                look.closeFind();
                event.accepted = true;
                return;
            }
            if (look.ocrOpen && ctrl && !alt && !shift && k === Qt.Key_F) {
                look.openFind();
                event.accepted = true;
                return;
            }
            if (look.ocrOpen && !look.finding && !ctrl && !alt && !shift && k === Qt.Key_J) {
                look.toggleJoin();
                event.accepted = true;
                return;
            }
            if (k === Qt.Key_Escape && look.ocrOpen) {
                look.closeText();
                event.accepted = true;
                return;
            }
            if (ctrl && !alt && k === Qt.Key_C) {
                look.copyText(!!shift);
                event.accepted = true;
                return;
            }
            if (ctrl && !alt && k === Qt.Key_A && !look.editing) {
                look.selectText();
                event.accepted = true;
                return;
            }
        }
        if (field && field.inputMethodComposing) return;
        if (panel.mode === "browse" && field && field.activeFocus && field.text !== "") {
            if (!alt && (k === Qt.Key_Left || k === Qt.Key_Right || k === Qt.Key_Home || k === Qt.Key_End
                         || (ctrl && (k === Qt.Key_A || k === Qt.Key_X || k === Qt.Key_Z)) || (shift && k === Qt.Key_Delete))) return;
            if (ctrl && k === Qt.Key_K) { panel.toggleMode("actions"); event.accepted = true; return; }
            const edit = Readline.applyReadline(k, m, field.text, field.cursorPosition, field.selectionStart, field.selectionEnd);
            if (edit.handled) { field.text = edit.text; field.cursorPosition = edit.cursor; event.accepted = true; return; }
            if (ctrl && !shift && k === Qt.Key_E) return;
        }
        const c = chordOf(event);
        const r = ClipState.route(panel.mode, c);
        if (r.mode !== undefined) panel.setMode(r.mode);
        if (r.next === "ignore") return;
        if (r.next === "done") { event.accepted = true; return; }
        if (r.next === "overlay") {
            const o = panel.mode === "actions" ? panel.actionMenu : panel.mode === "filter" ? panel.filterMenu : panel.mode === "date" ? panel.datePicker : null;
            if (o) o.key(event);
            event.accepted = true;
            return;
        }
        if (c === "read") panel.reading = !panel.reading;
        else if (c === "look") panel.run("quicklook");
        else if (c === "wipe") panel.run("wipe");
        else if (c === "escape") {
            const step = ClipState.escapeStep({ marks: panel.markedCount, query: field ? field.text : "", filter: panel.filter, date: !!(panel.dateFrom || panel.dateTo) });
            if (step === "marks") panel.clearMarks();
            else if (step === "query") field.text = "";
            else if (step === "filter") panel.filter = "all";
            else if (step === "date") panel.setDate(0, 0, "");
            else Clipboard.open = false;
        }
        else if (ctrl && !shift && k === Qt.Key_Z) { if (!panel.undoDelete()) return; }
        else if (alt && k === Qt.Key_Left) panel.backToLast();
        else if (shift && (k === Qt.Key_Right || k === Qt.Key_Left) && !ctrl) {
            if (field && field.text !== "") return;
            const i = panel.entries.findIndex(r => r.key === panel.curKey);
            const j = Math.max(0, Math.min(panel.entries.length - 1, i + (k === Qt.Key_Right ? 1 : -1)));
            if (i >= 0 && panel.entries[j]) { panel.mark(panel.curKey, true); panel.markRange(panel.entries[j].key); }
        }
        else if (ctrl && k === Qt.Key_A && field && field.text === "") panel.markAll();
        else if (panel.qlOpen && panel.quickLook && !ctrl && !alt && (k === Qt.Key_Up || k === Qt.Key_Down || k === Qt.Key_PageUp || k === Qt.Key_PageDown || k === Qt.Key_Home || k === Qt.Key_End))
            panel.quickLook.scroll(k === Qt.Key_Up ? -56 : k === Qt.Key_Down ? 56 : k === Qt.Key_PageUp ? -0.85 : k === Qt.Key_PageDown ? 0.85 : k === Qt.Key_Home ? -Infinity : Infinity);
        else if (k === Qt.Key_Right || k === Qt.Key_Down) panel.move(1);
        else if (k === Qt.Key_Left || k === Qt.Key_Up) panel.move(-1);
        else if (k === Qt.Key_PageDown) panel.move(5);
        else if (k === Qt.Key_PageUp) panel.move(-5);
        else if ((k === Qt.Key_Home || k === Qt.Key_End) && (ctrl || (field && field.text === ""))) panel.move(k === Qt.Key_Home ? -1e6 : 1e6);
        else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && ctrl) panel.run("open");
        else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && shift) panel.run("copy");
        else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && !panel.entry && !panel.dictation && !panel.query && panel.filter !== "pinned" && !Welcome.collecting("clipboard")) Welcome.setCollecting("clipboard", true);
        else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && !panel.entry && panel.dictation && Clipboard.dictationState === "unavailable") Clipboard.refreshDictation();
        else if (k === Qt.Key_Return || k === Qt.Key_Enter) panel.run("paste");
        else if (ctrl && shift && k === Qt.Key_E) panel.run("nvim");
        else if (ctrl && k === Qt.Key_P) panel.run("pin");
        else if (ctrl && k === Qt.Key_E) panel.run("edit");
        else if (ctrl && k === Qt.Key_O) panel.run("ocr");
        else if (ctrl && k === Qt.Key_S) panel.run("save");
        else if (ctrl && k === Qt.Key_H) panel.run("reveal");
        else if (ctrl && k === Qt.Key_R) { if (panel.quickLook) panel.quickLook.raw = !panel.quickLook.raw; }
        else if ((shift && k === Qt.Key_Delete) || (ctrl && k === Qt.Key_X && field && !field.selectedText)) panel.run("delete");
        else if (k === Qt.Key_Backspace && field && field.text === "" && panel.filter !== "all") panel.filter = "all";
        else if (Nav.tabCycle(k, m)) {
            const i = panel.filters.findIndex(f => f.id === panel.filter);
            panel.filter = panel.filters[Nav.cycleIndex(i, panel.filters.length, Nav.tabCycle(k, m))].id;
        }
        else if (alt && k >= Qt.Key_1 && k <= Qt.Key_9) {
            const r = panel.entries[k - Qt.Key_1];
            if (r) { panel.selKey = r.key; panel.run("paste"); }
        }
        else return;
        event.accepted = true;
    }
}
