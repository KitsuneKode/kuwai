// A scrollbar that stays out of the way until you reach for it (Fluid
// Functionalism): a 4px, 8%-white thumb that widens to 6px and darkens on
// hover; it shows while scrolling (160ms in, 120ms out) and only when there
// is something to scroll. Drag it, or click the track to go there.
//
//   ScrollHint { flickable: list }   (anchor it to the flickable's right edge)
//   ScrollHint { flickable: list; inside: true }
//                                    it seats itself in the list's own right edge,
//                                    over the rows; for a list in a Column, where
//                                    a written-in hint would become a row
//
// It shows itself only while its list is shown and scrolls: don't bind its
// `visible` (an override kept its drag handle live over a list that didn't
// scroll).
import QtQuick
import qs.config
import "scrollHint.mjs" as H

Item {
    id: bar

    required property Flickable flickable
    property bool inside: false
    Component.onCompleted: if (inside) {
        parent = flickable;                 // the Flickable itself, not its content: it doesn't scroll away
        anchors.top = flickable.top;
        anchors.bottom = flickable.bottom;
        anchors.right = flickable.right;
        z = 2;
    }
    readonly property bool needed: flickable.visible && flickable.contentHeight + flickable.topMargin + flickable.bottomMargin > flickable.height + 1
    property bool recently: false

    width: Theme.s5
    visible: needed
    readonly property bool held: area.dragging
    opacity: needed && (recently || hover.hovered || held) ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: bar.opacity > 0.5 ? Theme.quickMs : Theme.microMs } }

    Connections {
        target: bar.flickable
        function onContentYChanged() { bar.recently = true; idle.restart(); }
    }
    Timer { id: idle; interval: 900; onTriggered: bar.recently = false }

    HoverHandler { id: hover }

    NumberAnimation { id: jump; target: bar.flickable; property: "contentY"; duration: Theme.glideMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }

    MouseArea {
        id: area
        anchors.fill: parent
        visible: bar.opacity > 0
        enabled: bar.opacity > 0
        preventStealing: true
        Accessible.ignored: true
        property bool dragging: false
        property real fromY: 0
        property real startY: 0
        onPressed: m => {
            jump.stop();
            const f = bar.flickable;
            dragging = true;
            fromY = m.y;
            if (m.y >= thumb.y && m.y <= thumb.y + thumb.height) { startY = f.contentY; return; }
            startY = H.contentYAt(H.trackFraction(m.y, bar.height, thumb.height), f);
            jump.from = f.contentY;
            jump.to = startY;
            if (Theme.reduceMotion) f.contentY = startY; else jump.restart();
        }
        onPositionChanged: m => {
            if (!dragging || Math.abs(m.y - fromY) < 1) return;
            jump.stop();
            bar.flickable.contentY = H.dragTo(startY, m.y - fromY, bar.height - thumb.height, bar.flickable);
        }
        onReleased: dragging = false
        onCanceled: dragging = false
    }

    Rectangle {
        id: thumb
        readonly property real ratio: Math.min(1, bar.flickable.visibleArea.heightRatio)
        anchors.right: parent.right
        anchors.rightMargin: 2
        width: hover.hovered || bar.held ? 6 : 4
        radius: width / 2
        height: Math.max(24, bar.height * ratio)
        y: (bar.height - height) * Math.max(0, Math.min(1, bar.flickable.visibleArea.yPosition / Math.max(0.0001, 1 - ratio)))
        color: Theme.ink(bar.held ? 0.16 : hover.hovered ? 0.12 : 0.08)
        Behavior on width { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.quickMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
    }
}
