import QtQuick
import qs.config
import qs.components

Column {
    id: empty
    property string icon: ""
    property string iconStyle: "duotone"
    property string glyph: ""
    property string title: ""
    property string body: ""
    property string actionLabel: ""
    property string actionKind: "secondary"
    readonly property string resolvedIcon: icon !== "" ? icon : (glyph !== "" ? Icons.phosphorForNerd(glyph.codePointAt(0)) : "")
    signal actionTriggered()

    spacing: Theme.s2
    width: parent ? parent.width : Theme.sp(260)

    Icon {
        visible: empty.resolvedIcon !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        name: empty.resolvedIcon
        style: empty.iconStyle
        size: Theme.sp(Theme.glyphXL)
        color: Theme.textTertiary
    }

    Text {
        visible: empty.resolvedIcon === "" && empty.glyph !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: empty.glyph
        font.family: Theme.fontGlyph
        font.pixelSize: Theme.sp(Theme.tTitle1)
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
