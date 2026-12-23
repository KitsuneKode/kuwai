import QtQuick
import qs.config
import qs.components

Rectangle {
    id: tile
    property string icon: ""
    property string title: ""
    property string sub: ""
    property bool lit: false
    width: Theme.sp(168)
    height: Theme.sp(112)
    radius: Theme.r2
    color: lit ? Theme.tint(Theme.accent, Theme.tintChip) : Theme.wash(2)
    border.width: lit ? Theme.focusRingW : 1
    border.color: lit ? Theme.accent : Theme.edge(2)
    scale: lit && !Theme.reduceMotion ? 1.02 : 1
    Behavior on color { ColorAnimation { duration: Theme.colorMs } }
    Behavior on scale { NumberAnimation { duration: Theme.pressMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    Column {
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Theme.s2; rightMargin: Theme.s2 }
        spacing: Theme.s1
        Icon {
            anchors.horizontalCenter: parent.horizontalCenter
            name: tile.icon
            size: Theme.sp(Theme.glyphL)
            active: tile.lit
            color: tile.lit ? Theme.accentText : Theme.textSecondary
        }
        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            text: tile.title
            size: Theme.tCallout; weight: Theme.wSemibold
            color: Theme.textPrimary
        }
        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideMiddle
            text: tile.sub
            size: Theme.tFootnote
            color: Theme.textTertiary
        }
    }
    Accessible.role: Accessible.Button
    Accessible.name: tile.title + ": " + tile.sub
}
