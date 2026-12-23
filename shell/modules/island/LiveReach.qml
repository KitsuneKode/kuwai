import QtQuick
import qs.config
import qs.services

Item {
    id: reach
    required property var win
    readonly property bool wanted: Live.showing && !Live.byKey && win.panelHere
    readonly property bool hovered: visible && over.hovered
    Accessible.ignored: true
    property real from: 0
    property real to: 0
    visible: wanted && to > from
    function hold() {
        const out = win.split.pills.filter(p => p.visible && p.enabled);
        from = Math.min(win.frame.x, ...out.map(p => p.x));
        to = Math.max(win.frame.x + win.frame.width, ...out.map(p => p.x + p.width));
    }
    Connections { target: Live; function onReaching(name) { if (name === reach.win.screenName) reach.hold(); } }
    x: from
    width: Math.max(1, to - from)
    height: win.top + win.restH + Theme.s2
    HoverHandler { id: over; onHoveredChanged: { Live.over = hovered; reach.win.syncHover(); } }
    LiveWheel { anchors.fill: parent; screenName: reach.win.screenName }
    TapHandler { onTapped: Live.openCurrent("pointer") }
}
