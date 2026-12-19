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
    Loader {
        active: Settings.focusZoom && ring.focused && ring.keyed && ring.visible && !!ring.host
            && ring.focusOf !== ring.host.contentItem && ring.focusOf.width > 0 && ring.focusOf.height > 0
            && [Accessible.Button, Accessible.CheckBox, Accessible.Slider, Accessible.PageTab, Accessible.ComboBox].includes(ring.focusOf.Accessible.role)
        sourceComponent: Rectangle {
            id: lens
            objectName: "kuwai-focus-lens"
            parent: ring.host ? ring.host.contentItem : null
            readonly property Item target: ring.focusOf
            readonly property real magnification: parent && target ? Math.min(1.6, (parent.width - Theme.s5 * 2) / target.width) : 0
            readonly property point origin: target && parent ? target.mapToItem(parent, 0, 0) : Qt.point(0, 0)
            readonly property real above: origin.y - height - Theme.s3
            readonly property real below: origin.y + (target?.height || 0) + Theme.s3
            visible: !!parent && !!target && magnification > 1 && (above >= 0 || below + height <= parent.height)
            enabled: false
            Accessible.ignored: true
            z: 10000
            width: Math.ceil((target?.width || 0) * magnification) + Theme.s4
            height: Math.ceil((target?.height || 0) * magnification) + Theme.s4
            x: parent ? Math.max(0, Math.min(parent.width - width, origin.x + ((target?.width || 0) - width) / 2)) : 0
            y: above >= 0 ? above : below
            radius: Theme.r3
            color: Theme.glassSolid
            border.color: Theme.focusRing
            ShaderEffectSource {
                anchors.fill: parent
                anchors.margins: Theme.s2
                sourceItem: lens.visible ? lens.target : null
                smooth: true
            }
        }
    }
}
