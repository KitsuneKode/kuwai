import QtQuick
import qs.config

Item {
    id: grip
    required property Pull pull
    readonly property bool lit: pull.held || area.containsMouse
    implicitWidth: Theme.sp(180)
    implicitHeight: Theme.s5
    Accessible.role: Accessible.Button
    PullHandler { pull: grip.pull }
    MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: grip.pull.held ? Qt.ClosedHandCursor : Qt.OpenHandCursor }
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - height - Theme.s1 - 1
        width: Theme.s5 + Theme.s2; height: 3; radius: height / 2
        color: grip.lit ? Theme.edge(4) : Theme.edge(1)
        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
    }
}
