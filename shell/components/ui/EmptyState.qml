import QtQuick
import qs.config
import qs.components

Column {
    id: empty
    property string icon: ""
    property string iconStyle: "duotone"
    property string glyph: ""
    property string art: ""
    property string title: ""
    property string body: ""
    property string actionLabel: ""
    property string actionKind: "secondary"
    signal actionTriggered()

    spacing: Theme.s2
    width: parent ? parent.width : Theme.sp(260)

    EmptyArt { anchors.horizontalCenter: parent.horizontalCenter; name: empty.art }

    Icon {
        visible: empty.art === "" && (empty.icon !== "" || empty.glyph !== "")
        anchors.horizontalCenter: parent.horizontalCenter
        name: empty.icon
        nerd: empty.glyph
        style: empty.iconStyle
        size: Theme.sp(Theme.glyphXL)
        color: Theme.textTertiary
    }

    Label {
        visible: empty.title !== ""
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        text: empty.title
        size: Theme.tHeadline
        weight: Theme.wSemibold
        color: Theme.textPrimary
    }

    Label {
        visible: empty.body !== ""
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        text: empty.body
        size: Theme.tSub
        color: Theme.textSecondary
    }

    Button {
        visible: empty.actionLabel !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        kind: empty.actionKind
        text: empty.actionLabel
        onClicked: empty.actionTriggered()
    }
}
