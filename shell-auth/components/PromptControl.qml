import QtQuick
import qs.config

Item {
    id: button
    required property string icon
    required property string label
    property bool caption: false
    signal clicked()
    implicitHeight: Theme.sp(40)
    implicitWidth: caption ? line.implicitWidth + Theme.s2 : implicitHeight
    activeFocusOnTab: visible && enabled
    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.onPressAction: if (enabled) clicked()
    Shortcut {
        sequences: ["Return", "Enter", "Space"]
        enabled: button.activeFocus && button.enabled
        autoRepeat: false
        onActivated: button.clicked()
    }
    Row {
        id: line
        anchors.centerIn: parent
        spacing: Theme.s1
        scale: area.pressed ? Theme.pressScaleSmall : 1
        PromptIcon {
            anchors.verticalCenter: parent.verticalCenter
            name: button.icon
            size: Theme.sp(button.caption ? Theme.tSub : Theme.tTitle3)
            color: area.containsMouse || button.activeFocus ? Theme.textPrimary : Theme.textSecondary
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            visible: button.caption
            size: Theme.tSub
            weight: Theme.wMedium
            text: button.label
            color: area.containsMouse || button.activeFocus ? Theme.textPrimary : Theme.textSecondary
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: button.clicked()
    }
    FocusRing { gap: -Theme.s1; cornerRadius: Theme.r2 }
}
