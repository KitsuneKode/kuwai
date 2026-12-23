import QtQuick
import "rowWindow.mjs" as W

QtObject {
    id: win
    required property Item scope
    property real reach: 0.6
    property bool live: true
    readonly property var held: ({ rows: [], sweptAt: 0, from: 0, end: false, grown: false, over: false })
    property var sizes: ({})
    readonly property Flickable flick: {
        for (let p = scope ? scope.parent : null; p; p = p.parent)
            if (p.contentY !== undefined && p.flickableDirection !== undefined) return p;
        return null;
    }

    function add(row) { held.rows.push(row); later(); }
    function drop(row) {
        const i = held.rows.indexOf(row);
        if (i >= 0) held.rows.splice(i, 1);
    }
    function later() { Qt.callLater(win.settle); }
    function settle() {
        if (held.over || !live || !flick) return;
        const boxes = [];
        let last = null;
        for (const row of held.rows) {
            if (row.parent === last) continue;
            last = row.parent;
            let deep = 0;
            for (let p = last; p && p !== flick.contentItem; p = p.parent) deep++;
            for (let p = last; p && p !== flick.contentItem; p = p.parent, deep--)
                if (typeof p.forceLayout === "function" && !boxes.some(b => b.item === p)) boxes.push({ item: p, deep: deep });
        }
        boxes.sort((a, b) => b.deep - a.deep).forEach(b => b.item.forceLayout());
        if (held.grown && !flick.moving) flick.contentY = Math.max(flick.contentY, flick.contentHeight + flick.bottomMargin - flick.height);
        held.grown = false;
        sweep();
    }
    function top(row) { return row.mapToItem(flick.contentItem, 0, 0).y; }
    function sweep() {
        if (held.over || !live || !flick || flick.height <= 0) return;
        held.from = held.sweptAt;
        held.sweptAt = flick.contentY;
        held.end = flick.contentY > 0 && flick.atYEnd;
        for (const row of held.rows.slice()) {
            const step = W.place(top(row), row.height, flick.contentY, flick.height, reach);
            if (step === "now") row.load();
            else if (step === "soon") row.prepare();
            else if (step === "far") row.unload();
        }
        held.from = flick.contentY;
        held.end = false;
    }
    function grew(row, was) {
        held.grown = held.grown || held.end;
        if (flick && !flick.moving && W.above(top(row), was, flick.contentY, held.from)) flick.contentY += row.height - was;
    }
    function learn(row) {
        const next = W.learned(sizes, row.shape, row.height);
        if (next !== sizes) sizes = next;
    }
    onLiveChanged: if (live) later()
    Component.onDestruction: held.over = true
    property Connections moves: Connections {
        target: win.flick
        function onContentYChanged() { if (W.moved(win.held.sweptAt, win.flick.contentY, win.flick.height, win.reach)) win.sweep(); }
        function onHeightChanged() { win.later(); }
        function onContentHeightChanged() { win.later(); }
    }
}
