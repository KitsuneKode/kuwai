import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services

Rectangle {
    id: rr
    property bool open: false
    readonly property bool shown: !!Updates.restartPending && !Updates.running
    readonly property real textX: Theme.sp(42)
    visible: shown
    width: parent ? parent.width : 0
    implicitHeight: head.height + (open ? why.implicitHeight + Theme.s3 : 0)
    height: implicitHeight
    radius: Theme.r3 - 2
    color: Theme.wash(1)
    border.width: 1
    border.color: Theme.edge(1)
    clip: true
    Behavior on implicitHeight { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.reflowMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut } }

    Accessible.role: Accessible.Button
    readonly property string heading: Updates.restartReview ? "Before restarting" : "Restart when ready"
    Accessible.name: heading + ". " + Updates.restartReasons
    Accessible.expanded: open
    Accessible.onPressAction: open = !open
    activeFocusOnTab: true
    Keys.onSpacePressed: rr.open = !rr.open
    Keys.onReturnPressed: rr.open = !rr.open
    Keys.onEnterPressed: rr.open = !rr.open
    FocusRing { cornerRadius: rr.radius }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        Accessible.ignored: true
        cursorShape: Qt.PointingHandCursor
        onClicked: rr.open = !rr.open
    }

    Item {
        id: head
        width: parent.width
        height: Math.max(Theme.sp(Theme.rowMin), words.implicitHeight + Theme.s3)
        Icon {
            x: Theme.s3 + 2
            anchors.verticalCenter: parent.verticalCenter
            name: "arrow-clockwise"
            size: Theme.sp(Theme.glyphM)
            color: Theme.textSecondary
        }
        Column {
            id: words
            x: rr.textX
            width: act.x - x - Theme.s2
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Label { width: parent.width; elide: Text.ElideRight; text: rr.heading; size: Theme.tBody; weight: Theme.wMedium }
            Label { width: parent.width; elide: Text.ElideRight; text: Updates.restartSummary; size: Theme.tFootnote; color: Theme.textTertiary; visible: text !== "" }
        }
        Tip { text: Updates.restartReasons; shown: area.containsMouse && !rr.open }
        Icon {
            id: caret
            x: rr.width - width - Theme.s3
            anchors.verticalCenter: parent.verticalCenter
            name: "caret-down"
            size: Theme.sp(Theme.glyphS)
            color: Theme.textTertiary
            rotation: rr.open ? 180 : 0
            Behavior on rotation { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        }
        Button {
            id: act
            x: caret.x - width - Theme.s2
            anchors.verticalCenter: parent.verticalCenter
            kind: "quiet"
            text: Updates.restartReview ? (rr.open ? "Less" : "Details") : "Restart…"
            onClicked: if (Updates.restartReview) rr.open = !rr.open; else Updates.restart()
        }
    }
    Label {
        id: why
        x: rr.textX
        y: head.height
        width: rr.width - x - Theme.s3
        wrapMode: Text.Wrap
        text: Updates.restartReasons
        size: Theme.tFootnote
        color: Theme.textSecondary
        Accessible.ignored: !rr.open
        opacity: rr.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: rr.open ? Theme.enterMs : Theme.exitMs } }
    }
}
