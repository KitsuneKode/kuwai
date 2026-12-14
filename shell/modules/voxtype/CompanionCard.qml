import QtQuick
import qs.config

Item {
    id: card
    required property var cue
    property real energy: 0
    property real lean: 0
    property bool moving: true
    signal scoot()
    signal dismiss()
    readonly property real sprite: Math.min(Theme.sp(124), 158)
    implicitWidth: sprite + Theme.s3
    implicitHeight: sprite + Theme.s5 * 2

    Item {
        id: buddy
        width: card.sprite
        height: width
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        Sprout {
            anchors.fill: parent
            pose: card.cue.pose
            energy: card.energy
            moving: card.moving
            lean: card.lean
        }
        Accessible.role: Accessible.Button
        Accessible.name: "Move Kuu to the other side"
        Accessible.onPressAction: card.scoot()
        TapHandler { onTapped: card.scoot() }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: card.dismiss() }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
    }
    readonly property Item character: buddy
}
