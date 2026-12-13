import QtQuick
import qs.components
import qs.components.ui as Ui
import qs.config

Item {
    id: card
    required property var cue
    property real energy: 0
    property real lean: 0
    property bool moving: true
    property bool cancellable: false
    signal scoot()
    signal dismiss()
    signal review()
    readonly property real sprite: Math.min(Theme.sp(124), 158)
    readonly property bool asking: cue.pose === "ask"
    readonly property int pad: Theme.s3
    implicitWidth: Theme.sp(236) + sprite + pad
    implicitHeight: Math.max(sprite, bubble.height) + Theme.s5 * 2

    GlassCard {
        id: bubble
        level: "menu"
        radius: Theme.r3
        anchors.right: buddy.left
        anchors.rightMargin: -card.pad
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(card.width - card.sprite, Math.max(copy.implicitWidth, hint.implicitWidth, controls.implicitWidth) + Theme.s4 * 2)
        height: stack.implicitHeight + card.pad * 2
        Column {
            id: stack
            x: Theme.s4
            y: card.pad
            width: parent.width - x * 2
            spacing: Theme.s1
            Label {
                id: copy
                text: card.cue.line
                size: Theme.tHeadline
                weight: Theme.wSemibold
                rounded: true
                color: Theme.textPrimary
                width: parent.width
                wrapMode: Text.Wrap
            }
            Label {
                id: hint
                visible: text !== ""
                text: card.cue.hint || ""
                size: Theme.tSub
                color: Theme.textSecondary
                width: parent.width
                wrapMode: Text.Wrap
            }
            Row {
                id: controls
                visible: card.asking || card.cancellable
                spacing: Theme.s2
                Ui.Button {
                    visible: card.asking
                    text: card.cue.open ? "Open" : "Review"
                    size: Theme.tSub
                    height: Math.max(implicitHeight, Theme.s5 + Theme.s4)
                    onClicked: card.review()
                }
                Ui.Button {
                    visible: card.asking || card.cancellable
                    text: card.asking ? "Leave it" : "Cancel"
                    kind: "quiet"
                    size: Theme.tSub
                    height: Math.max(implicitHeight, Theme.s5 + Theme.s4)
                    onClicked: card.dismiss()
                }
            }
        }
    }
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
        activeFocusOnTab: true
        Keys.onSpacePressed: card.scoot()
        Keys.onReturnPressed: card.scoot()
        Keys.onEnterPressed: card.scoot()
        Keys.onEscapePressed: card.dismiss()
        FocusRing { cornerRadius: buddy.width / 2 }
        TapHandler { onTapped: card.scoot() }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: card.dismiss() }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
    }
    readonly property Item character: buddy
    readonly property Item actions: controls
}
