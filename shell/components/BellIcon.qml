// Island bell: glyph + capped badge (9+). Click → Notifications; right-click / hold → Do Not Disturb.
import QtQuick
import qs.config

Item {
    id: bell
    property int count: 0
    property bool muted: false
    property bool dnd: false
    property bool missed: false
    property bool urgent: false
    property string tip: ""
    property bool suppressTip: false
    property color badgeTone: Theme.accent
    signal tapped()
    signal quickPressed()

    implicitWidth: Math.max(34, glyph.width + (badge.visible ? badge.width - badge.tuck : 0) + Theme.sp(4))
    implicitHeight: Math.max(26, badge.visible ? badge.height : 0)

    Icon {
        id: glyph
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: badge.visible ? -(badge.width - badge.tuck) / 2 : 0
        name: muted ? "bell-slash" : "bell"
        size: Theme.glyphM
        active: count > 0 || missed
        color: dnd ? Theme.textPrimary : muted ? Theme.textTertiary : (count > 0 ? Theme.accent : Theme.textSecondary)
    }

    Rectangle {
        id: badge
        readonly property real tuck: Math.floor((width - badgeLbl.implicitWidth) / 2)
        visible: count > 0 && !muted
        anchors.left: glyph.right
        anchors.leftMargin: -tuck
        anchors.verticalCenter: glyph.top
        anchors.verticalCenterOffset: Theme.sp(4)
        height: badgeLbl.implicitHeight + Theme.sp(4)
        radius: height / 2
        width: Math.max(height, badgeLbl.implicitWidth + Theme.sp(8))
        color: Theme.lively(badgeTone)
        border.width: 1
        border.color: Qt.alpha(Theme.cutout, 0.85)
        Label {
            id: badgeLbl
            anchors.centerIn: parent
            height: effectivePx
            verticalAlignment: Text.AlignVCenter
            text: count > 9 ? "9+" : String(count)
            size: Theme.tCaption
            weight: Theme.wSemibold
            rounded: true
            color: Theme.inkOnLight
            tabular: true
        }
    }

    Rectangle {
        visible: count === 0 && missed && !muted
        anchors.right: glyph.right
        anchors.top: glyph.top
        anchors.rightMargin: -2
        anchors.topMargin: -1
        width: 8
        height: 8
        radius: 4
        color: urgent ? Theme.critical : badgeTone
        border.width: 1.5
        border.color: Qt.alpha(Theme.cutout, 0.85)
    }

    property bool holdDone: false

    MouseArea {
        id: area
        anchors.fill: parent
        anchors.margins: -4
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        pressAndHoldInterval: 350
        onPressed: m => { if (m.button === Qt.LeftButton) bell.holdDone = false; }
        onPressAndHold: { bell.holdDone = true; bell.quickPressed(); }
        onClicked: m => {
            if (bell.holdDone) { bell.holdDone = false; return; }
            if (m.button === Qt.RightButton || (m.modifiers & Qt.ControlModifier))
                bell.quickPressed();
            else
                bell.tapped();
        }
    }

    Tip {
        text: bell.tip + "\nClick: Notifications · right-click, hold or Ctrl+click: Do Not Disturb"
        shown: area.containsMouse && !bell.suppressTip
        below: true
    }
    Accessible.role: Accessible.Button
    Accessible.name: muted ? "Notifications, muted" : count > 0 ? "Notifications, " + count + " new" : "Notifications"
    Accessible.description: bell.tip
    Accessible.onPressAction: bell.tapped()
    FocusRing { cornerRadius: 13; gap: 2 }
}
