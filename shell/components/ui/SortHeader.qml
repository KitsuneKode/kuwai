import QtQuick
import qs.config
import qs.components

Item {
    id: sh
    property string text: ""
    property string name: text
    property bool active: false
    property bool ascending: false
    property string said: ""
    signal picked()

    implicitHeight: Theme.sp(24)
    activeFocusOnTab: true
    Accessible.role: Accessible.ColumnHeader
    Accessible.name: "Sort by " + name
    Accessible.description: active ? said : ""
    Accessible.onPressAction: sh.picked()
    Keys.onPressed: e => {
        if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { sh.picked(); e.accepted = true; }
    }

    Row {
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        spacing: Theme.s1 / 2
        Icon {
            visible: sh.active
            anchors.verticalCenter: parent.verticalCenter
            name: sh.ascending ? "arrow-up" : "arrow-down"
            size: Theme.sp(Theme.tCaption)
            color: Theme.textSecondary
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            text: sh.text
            size: Theme.tFootnote; weight: Theme.wSemibold
            color: sh.active || area.containsMouse ? Theme.textSecondary : Theme.textTertiary
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: sh.picked()
    }
    FocusRing { cornerRadius: Theme.r1 }
}
