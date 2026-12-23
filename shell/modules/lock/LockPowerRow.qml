import QtQuick
import qs.config
import qs.components

Pressable {
    id: line
    property string glyph: ""
    row: true
    cornerRadius: Theme.r2
    height: Math.max(Theme.sp(36), words.implicitHeight + Theme.s3)
    tabStop: false
    Accessible.role: Accessible.MenuItem
    Rectangle {
        anchors.fill: parent
        radius: line.cornerRadius
        color: line.hovered || line.activeFocus ? Theme.wash(2) : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
    }
    Icon { id: mark; x: Theme.s2; anchors.verticalCenter: parent.verticalCenter; name: line.glyph; size: Theme.sp(Theme.glyphS); color: Theme.textSecondary }
    Label {
        id: words
        anchors { left: mark.right; leftMargin: Theme.s2; right: parent.right; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
        text: line.label
        elide: Text.ElideRight
        size: Theme.tCallout
        color: Theme.textPrimary
    }
}
