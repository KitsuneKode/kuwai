import QtQuick
import "../services/keynav.mjs" as Nav

Item {
    id: keys
    required property Item scope
    property Item surface: null
    readonly property var keyMap: surface && surface.keyMap !== undefined ? surface.keyMap : null
    property KeyPath path: KeyPath { scope: keys.scope }
    readonly property var win: scope.Window.window
    readonly property Item held: win ? win.activeFocusItem : null
    readonly property bool holds: !!held && path.owns(held)
    property var intercept: null
    Keys.onPressed: e => {
        if ((intercept && intercept(e)) || handle(e)) e.accepted = true;
    }
    signal sheetAsked()
    onHeldChanged: if (holds) path.note(held)

    property Connections atControl: Connections {
        target: keys.holds ? keys.held.Keys : null
        function onPressed(event) {
            if (event.accepted) return;
            if (event.text === "?" && keys.keyMap?.move && keys.held === keys.keyMap.field && !keys.held.length && !keys.held.inputMethodComposing) {
                event.accepted = true;
                keys.sheetAsked();
            } else if (keys.tab(event)) event.accepted = true;
        }
    }

    function mainFlick() {
        let best = null;
        function visit(it) {
            if (!it || !it.visible) return;
            if (it.contentY !== undefined && it.flickableDirection !== undefined && it.contentHeight > it.height + 1
                && (!best || it.height > best.height)) best = it;
            for (const c of it.children) visit(c);
        }
        visit(scope);
        return best;
    }
    function scrollBy(f, dy) {
        const top = f.originY || 0, bottom = Math.max(top, top + f.contentHeight - f.height), was = f.contentY;
        f.contentY = dy === Infinity ? bottom : dy === -Infinity ? top : Math.max(top, Math.min(bottom, f.contentY + dy));
        return f.contentY !== was;
    }
    function reveal(item) { if (item && path.owns(item)) path.reveal(item); }
    function typing() { return !!held && held.cursorPosition !== undefined && held.selectedText !== undefined; }

    function tab(e) {
        const step = Nav.tabStep(e.key, e.modifiers);
        if (!step) return false;
        if (step === "next" && !path.holder(held, path.stops()) && showPlace()) return true;
        return path.tab(held, step === "next");
    }
    function showPlace() {
        const home = keyMap ? keyMap.home : null;
        return !!home && path.stops().indexOf(home) >= 0 && path.focusOn(home, true);
    }
    function arrow(dir) {
        const on = path.holder(held, path.stops()), f = mainFlick(), down = dir === "down", upright = down || dir === "up";
        const step = down ? 56 : -56;
        if (typing() && !upright && held.length > 0) return true;
        if (!on) {
            if (showPlace()) return true;
            if (f && upright && scrollBy(f, step)) return true;
            const s = path.stops().filter(it => !surface || within(it, surface));
            return s.length > 0 && path.focusOn(s[0], true);
        }
        const to = path.next(held, dir);
        if (f && upright && (!to || (within(to, f) && beyond(to, f) > f.height / 2)) && scrollBy(f, step)) return true;
        return path.go(held, dir);
    }
    function within(item, box) {
        for (let p = item; p; p = p.parent) if (p === box) return true;
        return false;
    }
    function beyond(item, f) {
        const y = item.mapToItem(f, 0, 0).y;
        return Math.max(0, y - f.height, -(y + item.height));
    }
    function control(item) {
        for (let p = item; p && p !== scope && p !== surface; p = p.parent)
            if (path.pressable.indexOf(p.Accessible.role) >= 0) return p;
        return null;
    }
    function act(e) {
        if (path.press(held)) return true;
        if (typing()) return false;
        if (control(held)) return true;
        if (!keyMap || !keyMap.act) return false;
        keyMap.act.run();
        return true;
    }
    function letter(e) {
        if (!keyMap || typing()) return false;
        if (e.text === "?") { sheetAsked(); return true; }
        const l = Nav.letterAt(keyMap.letters, e.text, e.modifiers), field = keyMap.field;
        if (l && !e.isAutoRepeat) l.run();
        if (l) return true;
        if (!field || !field.visible || !Nav.printable(e.text, e.modifiers)) return false;
        field.forceActiveFocus(Qt.TabFocusReason);
        field.insert(field.cursorPosition, e.text);
        return true;
    }

    function handle(e) {
        if (keyMap?.move && e.key === Qt.Key_O && e.modifiers === (Qt.ControlModifier | Qt.ShiftModifier)) {
            if (!e.isAutoRepeat) keyMap.move.clicked();
            return true;
        }
        if (Nav.chorded(e.modifiers)) return false;
        if (tab(e)) return true;
        const dir = Nav.direction(e.key);
        if (dir) return !(e.modifiers & Qt.ShiftModifier) && arrow(dir);
        const press = Nav.activates(e.key);
        if (press && (e.isAutoRepeat ? !!path.holder(held, path.stops()) : act(e))) return true;
        if ((e.key === Qt.Key_Home || e.key === Qt.Key_End) && path.ends(held, e.key === Qt.Key_End)) return true;
        if (letter(e)) return true;
        const f = mainFlick();
        if (!f || typing()) return false;
        const page = f.height * 0.85, shift = !!(e.modifiers & Qt.ShiftModifier);
        const by = e.key === Qt.Key_PageDown ? page : e.key === Qt.Key_PageUp ? -page
            : e.key === Qt.Key_Space ? (shift ? -page : page) : e.key === Qt.Key_Home ? -Infinity : e.key === Qt.Key_End ? Infinity : 0;
        if (!by) return false;
        scrollBy(f, by);
        return true;
    }
}
