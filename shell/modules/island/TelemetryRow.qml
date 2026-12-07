import QtQuick
import qs.config
import qs.components

Item {
    id: r
    property string label
    property string value
    property string tone: ""

    width: parent ? parent.width : Theme.panelM
    implicitHeight: Math.max(Theme.sp(24), key.implicitHeight, val.implicitHeight)
    height: implicitHeight
    Accessible.role: Accessible.StaticText
    Accessible.name: label + ": " + value

    Label {
        id: key
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, r.width * 0.42)
        elide: Text.ElideRight
        text: r.label
        size: Theme.tFootnote
        color: Theme.textTertiary
    }
    Label {
        id: val
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        width: Math.min(implicitWidth, r.width - key.width - Theme.s3)
        horizontalAlignment: Text.AlignRight
        wrapMode: Text.Wrap
        maximumLineCount: 3
        elide: Text.ElideRight
        text: r.value
        size: Theme.tSub
        weight: Theme.wMedium
        tabular: true
        color: r.tone === "bad" ? Theme.red : r.tone === "warn" ? Theme.orange : Theme.textPrimary
        HoverHandler { id: valHover }
        Tip { text: r.value; shown: valHover.hovered && val.truncated; below: true }
    }
}
