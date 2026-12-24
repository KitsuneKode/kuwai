import QtQuick
import qs.config
import qs.components

Pressable {
    id: slow
    row: true
    label: "Why is my computer slow?"
    width: parent ? parent.width : 0
    height: Theme.sp(34)
    Accessible.description: "Looks for a few seconds and names the likeliest cause"
    Rectangle {
        anchors.fill: parent
        radius: Theme.r2
        color: slow.hovered ? Theme.rowHover : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
    }
    Icon { id: mark; x: Theme.s3; anchors.verticalCenter: parent.verticalCenter; name: "gauge"; size: Theme.sp(Theme.glyphS); color: Theme.textSecondary }
    Label {
        anchors { left: mark.right; leftMargin: Theme.s2; right: chevron.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
        elide: Text.ElideRight
        text: slow.label
        size: Theme.tBody
        weight: Theme.wMedium
    }
    Icon { id: chevron; anchors { right: parent.right; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter } name: "caret-right"; size: Theme.sp(Theme.glyphS); color: Theme.textTertiary }
}
