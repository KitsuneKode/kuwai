import QtQuick
import qs.config
import qs.components

Icon {
    property bool shown: false
    anchors { right: parent.right; top: parent.top; rightMargin: Theme.s2; topMargin: Theme.s1 }
    name: "caret-right"
    size: Theme.sp(Theme.tCaption)
    color: Theme.textTertiary
    opacity: shown ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: Theme.hoverMs } }
    Accessible.ignored: true
}
