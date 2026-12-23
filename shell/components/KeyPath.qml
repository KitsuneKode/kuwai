// A keyboard path through a part of a surface. Its stops are the items under
// `scope` that take Tab (activeFocusOnTab), shown and enabled. An item with a
// `keyGroup` (KeyGroup) holds one Tab stop for everything in it. go() moves to
// the nearest stop in an arrow's direction (services/keynav.mjs); tab() to the
// next group. A list that is one stop names its chosen row as `keyPlace`, so an
// arrow leaves from there, and hears `keyArrived` when keys bring focus. `home` is where the keyboard usually is (a search field): Esc, a
// typed character, and ↑ from the top go back to it (only a character opens a tucked one).
import QtQuick
import "../services/keynav.mjs" as Nav

QtObject {
    id: path
    required property Item scope
    property Item home: null
    function stops() {
        const out = [];
        function visit(it) {
            if (!it || !it.visible || it.opacity <= 0.01 || it.enabled === false) return;
            if (it !== path.scope && it.activeFocusOnTab) out.push(it);
            for (const c of it.children) visit(c);
        }
        visit(scope);
        return out;
    }
    function owns(item) {
        for (let p = item; p; p = p.parent) if (p === scope) return true;
        return false;
    }
    function holder(item, list) {
        for (let p = item; p && p !== scope; p = p.parent) if (list.indexOf(p) >= 0) return p;
        return null;
    }
    function focusOn(it, forward) {
        if (!it) return false;
        it.forceActiveFocus(forward ? Qt.TabFocusReason : Qt.BacktabFocusReason);
        if (it.keyArrived) it.keyArrived();
        reveal(it);
        return true;
    }
    function enter(forward) {
        const s = stops();
        return s.length ? focusOn(forward ? s[0] : s[s.length - 1], forward) : false;
    }
    property Item laneOwner: null
    property string laneAxis: ""
    property real lane: 0
    function groupOf(item) {
        let g = null;
        for (let p = item ? item.parent : null; p && p !== scope; p = p.parent) if (p.keyGroup) g = p;
        return g;
    }
    function note(item) {
        const stop = holder(item, stops());
        for (let p = stop ? stop.parent : null; p && p !== scope; p = p.parent) if (p.keyGroup) p.keyGroup.last = stop;
    }
    function place(stop) {
        const item = (stop.keyPlace && stop.keyPlace()) || stop, r = item.mapToItem(scope, 0, 0), regions = [];
        for (let p = stop.parent; p && p !== scope; p = p.parent)
            if (p.keyGroup || (p.contentY !== undefined && p.flickableDirection !== undefined)) regions.push(p);
        return { x: r.x, y: r.y, w: item.width, h: item.height, regions: regions };
    }
    function next(from, dir) {
        const s = stops(), at = s.indexOf(holder(from, s));
        if (at < 0) return null;
        const places = s.map(place), axis = dir === "left" || dir === "right" ? "x" : "y";
        if (laneOwner !== s[at] || laneAxis !== axis) lane = Nav.laneOf(places[at], dir, scope.width);
        laneAxis = axis;
        const i = Nav.nearest(places[at], places, dir, lane);
        return i < 0 ? null : s[i];
    }
    function go(from, dir) {
        const to = next(from, dir);
        if (!to) return false;
        focusOn(to, dir === "right" || dir === "down");
        laneOwner = to;
        return true;
    }
    function tab(from, forward) {
        const s = stops();
        if (!s.length) return false;
        const to = Nav.tabTo(s.map(it => {
            const g = groupOf(it);
            return { group: g, kept: !!g && it === (s.indexOf(g.keyGroup.last) >= 0 ? g.keyGroup.last : g.keyGroup.start) };
        }), s.indexOf(holder(from, s)), forward);
        return focusOn(s[to], forward);
    }
    function ends(from, last) {
        const s = stops(), at = holder(from, s), g = at ? groupOf(at) : null;
        if (!g) return false;
        const mine = s.filter(it => groupOf(it) === g);
        return focusOn(mine[last ? mine.length - 1 : 0], !last);
    }
    function nearest(item) {
        const all = [], shown = stops();
        function visit(it) {
            if (!it) return;
            if (it === item || (it !== path.scope && it.activeFocusOnTab)) all.push(it);
            for (const c of it.children) visit(c);
        }
        visit(scope);
        const at = all.indexOf(item);
        if (at < 0) return null;
        for (let i = at + 1; i < all.length; i++) if (shown.indexOf(all[i]) >= 0) return all[i];
        for (let i = at - 1; i >= 0; i--) if (shown.indexOf(all[i]) >= 0) return all[i];
        return null;
    }
    property var openHome: () => goHome("")
    function goHome(text) {
        if (!home || (!text && home.height <= 0)) return false;
        home.forceActiveFocus(Qt.OtherFocusReason);
        reveal(home);
        if (text && home.insert) home.insert(home.cursorPosition, text);
        return true;
    }
    function press(from) {
        const at = holder(from, stops());
        if (!at || pressable.indexOf(at.Accessible.role) < 0) return false;
        at.Accessible.pressAction();
        return true;
    }
    readonly property var pressable: [Accessible.Button, Accessible.CheckBox, Accessible.RadioButton, Accessible.PageTab, Accessible.Link,
        Accessible.ListItem, Accessible.MenuItem, Accessible.ComboBox, Accessible.ButtonMenu, Accessible.ButtonDropDown]
    function route(e) {
        const w = scope.Window.window, held = w ? w.activeFocusItem : null, dir = Nav.direction(e.key);
        if (e.key === Qt.Key_Escape) return goHome("");
        if (home && (e.text === "/" || (e.key === Qt.Key_F && e.modifiers === Qt.ControlModifier))) { openHome(); return true; }
        if (Nav.chorded(e.modifiers) || (e.text === "?" && home && !home.text)) return false;
        if (Nav.activates(e.key)) return e.isAutoRepeat || press(held);
        if (dir) return go(held, dir) || (dir === "up" ? goHome("") : true);
        if (Nav.tabStep(e.key, e.modifiers)) return tab(held, Nav.tabStep(e.key, e.modifiers) === "next");
        return Nav.printable(e.text, e.modifiers) && goHome(e.text);
    }
    function reveal(item) {
        for (let p = item.parent; p; p = p.parent) {
            if (p.contentItem === undefined || p.contentY === undefined || p.flickableDirection === undefined) continue;
            const r = item.mapToItem(p.contentItem, 0, 0), pad = 8;
            if (p.contentHeight > p.height) {
                if (r.y - pad < p.contentY) p.contentY = Math.max(0, r.y - pad);
                else if (r.y + item.height + pad > p.contentY + p.height) p.contentY = Math.min(p.contentHeight - p.height, r.y + item.height + pad - p.height);
            }
            if (p.contentWidth > p.width) {
                if (r.x - pad < p.contentX) p.contentX = Math.max(0, r.x - pad);
                else if (r.x + item.width + pad > p.contentX + p.width) p.contentX = Math.min(p.contentWidth - p.width, r.x + item.width + pad - p.width);
            }
        }
    }
}
