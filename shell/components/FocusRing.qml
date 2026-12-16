// The keyboard's ring: drawn around its parent while it has focus from Tab
// (never for the pointer — a click doesn't light it up). One look for every
// control: 2px soft white, 3px out (just inside, where a clipping parent would cut it), following the parent's corners.
import QtQuick
import qs.config

Rectangle {
    id: ring
    property real gap: Theme.focusRingGap
    property real cornerRadius: parent && parent.radius !== undefined ? parent.radius : 8
    property Item focusOf: parent
    property bool cursor: false
    property bool keyed: false
    property Item wired: null
    readonly property bool focused: !!focusOf && focusOf.activeFocus
    readonly property var host: Window.window
    onHostChanged: FocusVia.watch(host)
    onFocusedChanged: judge()
    Component.onCompleted: { FocusVia.watch(host); judge(); }
    function judge() {
        keyed = focused && FocusVia.keyed(focusOf);
        if (!focused || wired === focusOf) return;
        if (wired) wired.Keys.pressed.disconnect(keyHit);
        wired = focusOf;
        wired.Keys.pressed.connect(keyHit);
    }
    function keyHit() { if (focused) keyed = true; }
    readonly property bool shown: cursor || (focused && keyed)
    readonly property real at: shown && cramped() ? -1 : gap
    function cramped() {
        for (let p = parent.parent; p; p = p.parent) {
            if (!p.clip) continue;
            const r = parent.mapToItem(p, 0, 0);
            return r.x < gap || r.y < gap || r.x + parent.width > p.width - gap || r.y + parent.height > p.height - gap;
        }
        return false;
    }
    anchors.fill: parent
    anchors.margins: -at
    radius: Math.max(0, cornerRadius + at)
    color: "transparent"
    border.width: Theme.focusRingW
    border.color: Theme.focusRing
    visible: shown
    z: 100
}
