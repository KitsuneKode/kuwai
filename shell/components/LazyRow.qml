import QtQuick
import qs.config

Item {
    id: lazy
    required property RowWindow window
    required property Component row
    property string name
    property string description
    property bool stops: true
    property bool keep: false
    readonly property string shape: (description ? "two" : "one") + Theme.textScale
    property real estimate: window.sizes[shape] || Theme.sp(Theme.rowMin)
    property real seen: 0
    property Item item: null
    property var coming: null
    width: parent ? parent.width : 480
    height: item ? item.height : seen || estimate
    activeFocusOnTab: stops && (!item || activeFocus)
    Accessible.role: Accessible.Grouping
    Accessible.name: name
    Accessible.description: description
    Accessible.ignored: item !== null
    onWidthChanged: seen = 0
    onShapeChanged: seen = 0
    onActiveFocusChanged: if (activeFocus) enter()
    Component.onCompleted: window.add(lazy)
    Component.onDestruction: {
        if (coming) coming.onStatusChanged = undefined;
        if (window) window.drop(lazy);
    }

    function load() {
        if (coming) coming.forceCompletion();
        if (!item) take(row.createObject(lazy));
        return item;
    }
    function prepare() {
        if (item || coming) return;
        const inc = row.incubateObject(lazy);
        if (!inc) return;
        if (inc.status === Component.Ready) { take(inc.object); return; }
        coming = inc;
        inc.onStatusChanged = status => { if (status !== Component.Loading) lazy.take(inc.object); };
    }
    function take(made) {
        coming = null;
        if (!made) return;
        const was = height;
        polish(made);
        item = made;
        if (height !== was) window.grew(lazy, was);
        window.learn(lazy);
    }
    function polish(it) {
        for (const c of it.children) polish(c);
        if (it.spacing !== undefined) it.ensurePolished();
    }
    function holdsKeyboard() {
        for (let p = lazy.Window.activeFocusItem; p; p = p.parent) if (p === lazy) return true;
        return false;
    }
    function unload() {
        if (!item || keep || holdsKeyboard()) return;
        const old = item;
        seen = old.height;
        item = null;
        old.visible = false;
        old.destroy();
    }
    function stopIn(it) {
        for (const c of it.children) {
            if (!c.visible || c.enabled === false) continue;
            if (c.activeFocusOnTab) return c;
            const d = stopIn(c);
            if (d) return d;
        }
        return null;
    }
    function enter() {
        const it = load(), stop = it ? stopIn(it) : null;
        if (stop) stop.forceActiveFocus(Qt.TabFocusReason);
        return !!stop;
    }
}
