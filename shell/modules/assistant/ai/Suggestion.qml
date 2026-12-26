import QtQuick
import qs.config
import qs.components

Rectangle {
    id: root
    property string text: ""
    property string icon: "lightning"
    signal clicked()

    implicitHeight: Theme.sp(22) + 12
    implicitWidth: row.implicitWidth + 24
    radius: height / 2
    color: area.containsMouse ? Theme.tileHover : Theme.tileRest
    border.width: 1
    border.color: Theme.ink(area.containsMouse ? 0.14 : 0.08)
    scale: area.pressed ? Theme.pressScale : 1

    Behavior on scale { NumberAnimation { duration: area.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    Behavior on color { ColorAnimation { duration: Theme.colorMs } }
    Behavior on border.color { ColorAnimation { duration: Theme.colorMs } }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 7

        Icon {
            name: root.icon
            size: Theme.sp(Theme.tBody)
            color: area.containsMouse ? Theme.textPrimary : Theme.textTertiary
            anchors.verticalCenter: parent.verticalCenter
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        }

        Label {
            text: root.text
            size: Theme.tBody
            weight: Theme.wMedium
            color: area.containsMouse ? Theme.textPrimary : Theme.textSecondary
            anchors.verticalCenter: parent.verticalCenter
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: root.text
    Accessible.onPressAction: root.clicked()
    FocusRing {}
}
