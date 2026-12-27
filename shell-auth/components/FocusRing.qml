import QtQuick
import qs.config

Rectangle {
    id: ring
    property real gap: Theme.focusRingGap
    property real cornerRadius: parent && parent.radius !== undefined ? parent.radius : Theme.r1
    property Item focusOf: parent
    property bool cursor: false
    readonly property bool shown: cursor || (!!focusOf && focusOf.activeFocus && focusOf.focusReason !== Qt.MouseFocusReason)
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
