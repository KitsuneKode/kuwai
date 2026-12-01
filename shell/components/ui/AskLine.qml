import QtQuick
import qs.config
import qs.components

Item {
    id: line
    property string icon: "terminal-window"
    property string text
    implicitHeight: Math.max(mark.height, body.implicitHeight)
    implicitWidth: mark.width + Theme.s1 + body.implicitWidth
    Icon {
        id: mark
        anchors.verticalCenter: parent.verticalCenter
        name: line.icon
        size: Theme.sp(Theme.tCaption)
        color: Theme.textTertiary
    }
    Label {
        id: body
        anchors { left: mark.right; leftMargin: Theme.s1; right: parent.right; verticalCenter: parent.verticalCenter }
        text: line.text
        font.family: Theme.fontMono
        size: Theme.tFootnote
        color: Theme.textSecondary
        elide: Text.ElideRight
    }
}
