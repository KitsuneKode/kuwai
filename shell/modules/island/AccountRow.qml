import QtQuick
import qs.config
import qs.components
import qs.services

Rectangle {
    id: row
    property bool on: false
    signal picked()
    readonly property bool named: String(Account.info.realName || "").trim() !== ""

    height: Math.max(Theme.sp(52), words.implicitHeight + Theme.s3)
    radius: Theme.r2
    color: !on && area.containsMouse ? Theme.rowHover : "transparent"
    Behavior on color { ColorAnimation { duration: Theme.colorMs } }

    Avatar {
        id: face
        x: Theme.s1 + 2
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.sp(36); height: width
        path: Account.face
        stamp: Account.faceStamp
        name: Account.info.realName || ""
        user: Account.user
        textSize: Theme.tCallout
    }
    Column {
        id: words
        anchors { left: face.right; leftMargin: Theme.s2 + 2; right: parent.right; rightMargin: Theme.s1 + 2; verticalCenter: parent.verticalCenter }
        spacing: 1
        Label {
            width: parent.width
            elide: Text.ElideRight
            text: Account.name
            size: Theme.tBody
            weight: Theme.wSemibold
            color: row.on ? Theme.textPrimary : Theme.textSecondary
        }
        Label {
            width: parent.width
            elide: Text.ElideRight
            text: row.named ? Account.user : "kuwai account"
            size: Theme.tFootnote
            color: Theme.textTertiary
        }
    }
    MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: row.picked() }
    Accessible.role: Accessible.PageTab
    Accessible.name: "Account, " + Account.name
    Accessible.selected: row.on
    Accessible.onPressAction: row.picked()
}
