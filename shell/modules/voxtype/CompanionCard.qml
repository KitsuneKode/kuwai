import QtQuick
import qs.config
import qs.components

Item {
    id: card
    required property var cue
    property real energy: 0
    property real lean: 0
    property bool moving: true
    signal scoot()
    signal dismiss()
    implicitWidth: buddy.width + Theme.s3
    implicitHeight: buddy.height + Theme.s5 * 2

    Item {
        id: buddy
        width: bowl.implicitWidth
        height: bowl.implicitHeight
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        KuuBowl {
            id: bowl
            anchors.fill: parent
            pose: card.cue.pose
            verified: card.cue.verified === true
            ring: card.cue.ring === true
            moving: card.moving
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
