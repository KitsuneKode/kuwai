import QtQuick
import qs.config
import qs.components
import qs.services

Pressable {
    id: undo
    signal chosen()
    row: true
    label: "Undo the last update"
    visible: Updates.undo.offered && !Updates.running
    width: parent ? parent.width : 0
    height: Math.max(Theme.sp(44), words.implicitHeight + Theme.s3)
    Accessible.description: Updates.undo.rowDetail + ". Shows what goes back first."
    onActivated: undo.chosen()
    Rectangle {
        anchors.fill: parent
        radius: Theme.r2
        color: undo.hovered ? Theme.rowHover : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
    }
    Icon { id: mark; x: Theme.s3; anchors.verticalCenter: parent.verticalCenter; name: "arrow-u-up-left"; size: Theme.sp(Theme.glyphM); color: Theme.textSecondary }
    Column {
        id: words
        anchors { left: mark.right; leftMargin: Theme.s3; right: chevron.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
        spacing: 1
        Label { width: parent.width; elide: Text.ElideRight; text: "Undo the last update"; size: Theme.tBody; weight: Theme.wMedium }
        Label { width: parent.width; elide: Text.ElideRight; text: Updates.undo.rowDetail; size: Theme.tFootnote; color: Theme.textTertiary }
    }
    Icon { id: chevron; anchors { right: parent.right; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter } name: "caret-right"; size: Theme.sp(Theme.glyphS); color: Theme.textTertiary }
}
