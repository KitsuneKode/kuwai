import QtQuick
import qs.config
import qs.components
import qs.services
import "../../services/keynav.mjs" as Nav

Item {
    id: scrub

    required property var host
    height: 18
    readonly property bool can: !!scrub.host.p && scrub.host.p.canSeek && Media.length > 0
    property real dragF: -1
    readonly property real f: dragF >= 0 ? dragF : Media.fraction
    function nudge(seconds) {
        if (scrub.can) Media.seekTo(Math.max(0, Math.min(1 - 1 / Media.length, (Media.position + seconds) / Media.length)));
    }
    Label {
        id: elapsed
        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
        width: Theme.sp(44)
        text: Media.clock(scrub.f * Media.length)
        size: Theme.tFootnote; color: Theme.textTertiary
        tabular: true
    }
    Label {
        id: remain
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        width: Theme.sp(44); horizontalAlignment: Text.AlignRight
        text: Media.length > 0 ? "−" + Media.clock(Media.length - scrub.f * Media.length) : ""
        size: Theme.tFootnote; color: Theme.textTertiary
        tabular: true
    }
    Item {
        id: track
        anchors { left: elapsed.right; right: remain.left; leftMargin: 6; rightMargin: 6; verticalCenter: parent.verticalCenter }
        height: 18
        readonly property real value: scrub.f
        readonly property real from: 0
        readonly property real to: 1
        Accessible.role: Accessible.Slider
        Accessible.name: "Position, " + Media.clock(scrub.f * Media.length) + " of " + Media.clock(Media.length)
        Accessible.onIncreaseAction: scrub.nudge(10)
        Accessible.onDecreaseAction: scrub.nudge(-10)
        activeFocusOnTab: scrub.can
        Keys.onPressed: e => {
            if (!scrub.can || Nav.chorded(e.modifiers)) return;
            const big = e.modifiers & Qt.ShiftModifier ? 30 : 10;
            if (e.key === Qt.Key_Right) scrub.nudge(big);
            else if (e.key === Qt.Key_Left) scrub.nudge(-big);
            else if (e.key === Qt.Key_Home) Media.seekTo(0);
            else if (e.key === Qt.Key_End) scrub.nudge(Media.length);
            else return;
            e.accepted = true;
        }
        FocusRing { cornerRadius: Theme.r1; gap: 0 }
        readonly property bool active: trackArea.containsMouse || trackArea.pressed || activeFocus
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: track.active ? 8 : 5; radius: height / 2
            color: Theme.wash(3)
            Behavior on height { NumberAnimation { duration: Theme.quickMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            Rectangle {
                width: parent.width * scrub.f
                height: parent.height; radius: parent.radius
                color: track.active ? scrub.host.tint : Theme.ink(0.85)
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            }
        }
        MouseArea {
            id: trackArea
            anchors { fill: parent; topMargin: -6; bottomMargin: -6 }
            enabled: scrub.can
            hoverEnabled: true
            cursorShape: scrub.can ? Qt.PointingHandCursor : Qt.ArrowCursor
            preventStealing: true
            function at(x) { return Math.max(0, Math.min(1, x / width)); }
            onPressed: mouse => scrub.dragF = at(mouse.x)
            onPositionChanged: mouse => { if (pressed) scrub.dragF = at(mouse.x); }
            onReleased: mouse => { Media.seekTo(at(mouse.x)); release.restart(); }
            onCanceled: scrub.dragF = -1
        }
        Timer { id: release; interval: 350; onTriggered: scrub.dragF = -1 }
    }
}
