import QtQuick
import "../services/keynav.mjs" as Nav
import "../services/focusRecovery.mjs" as Recovery

QtObject {
    id: nav
    property int count: 0
    property int current: -1
    property string axis: "vertical"
    property int columns: 1
    property int page: 8
    property bool wrap: false
    property bool rtl: false
    property bool recoverOnShrink: true
    property var skip: null
    property var labels: null
    property bool activate: true
    property bool leaves: false
    property bool lit: true
    property string typed: ""
    property real typedAt: 0
    signal moved(int index)
    signal activated(int index)
    signal focusLost()

    function options() {
        return { axis: nav.axis, columns: nav.columns, page: nav.page, wrap: nav.wrap, rtl: nav.rtl, skip: nav.skip };
    }
    function recover(removedIndex) {
        const next = removedIndex !== undefined && removedIndex >= 0
            ? Recovery.recoverAfterRemoval(nav.current, removedIndex, nav.count, nav.skip)
            : Recovery.recoverIndex(nav.current, nav.count, nav.skip);
        if (next === nav.current) return next;
        if (next >= 0) nav.moved(next);
        else nav.focusLost();
        return next;
    }
    onCountChanged: {
        if (!nav.recoverOnShrink || nav.current < 0) return;
        if (nav.current >= nav.count || (nav.skip && nav.skip(nav.current))) nav.recover();
    }
    function label(i) {
        const l = nav.labels;
        return typeof l === "function" ? String(l(i) || "") : l && l[i] !== undefined ? String(l[i]) : "";
    }
    function seek(text) {
        const now = Date.now();
        nav.typed = Nav.extendBuffer(nav.typed, text, now - nav.typedAt);
        nav.typedAt = now;
        const names = [];
        for (let i = 0; i < nav.count; i++) names.push(nav.label(i));
        const i = Nav.typeahead(names, nav.current, nav.typed, nav.skip);
        if (i >= 0 && i !== nav.current) nav.moved(i);
        return i >= 0;
    }
    function handle(e) {
        if (Nav.chorded(e.modifiers)) return false;
        if (nav.activate && Nav.activates(e.key)) {
            if (nav.current < 0 || nav.current >= nav.count || (nav.skip && nav.skip(nav.current))) return false;
            if (!e.isAutoRepeat) nav.activated(nav.current);
            return true;
        }
        const opts = nav.options();
        if (Nav.navigates(e.key, opts)) {
            const shown = nav.lit || nav.current < 0 || nav.current >= nav.count;
            const i = shown ? Nav.move(e.key, nav.current, nav.count, opts) : nav.current;
            if (i < 0) return false;
            if (i !== nav.current || !shown) nav.moved(i);
            else if (nav.leaves && Nav.direction(e.key)) return false;
            return true;
        }
        if (nav.labels && Nav.printable(e.text, e.modifiers)) return nav.seek(e.text);
        return false;
    }
}
