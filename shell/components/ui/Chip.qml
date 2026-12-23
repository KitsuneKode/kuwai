// A small tinted label: a state, a count, a kind. Not pressable (that's a Button).
//
//   Chip { text: "Security"; tone: Theme.red; glyph: "\u{f0483}" }
import QtQuick
import qs.config
import qs.components

Rectangle {
    id: chip
    property string text
    property string glyph: ""
    property string icon: ""
    readonly property bool marked: glyph !== "" || icon !== ""
    property color tone: Theme.textSecondary
    property real maxWidth: 0
    readonly property color ink: Qt.tint(tone, Qt.alpha(Theme.textPrimary, 0.24))

    implicitHeight: Theme.sp(22)
    implicitWidth: {
        const natural = (chip.marked ? glyphText.implicitWidth + Theme.s1 : 0) + label.implicitWidth + Theme.s4;
        return maxWidth > 0 ? Math.min(natural, maxWidth) : natural;
    }
    radius: height / 2
    color: Theme.tint(tone, Theme.tintChip)

    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.s1
        Icon {
            id: glyphText
            visible: chip.marked
            anchors.verticalCenter: parent.verticalCenter
            name: chip.icon
            nerd: chip.glyph
            size: Theme.sp(Theme.tCaption)
            color: chip.ink
        }
        Label {
            id: label
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Math.max(0, chip.width - Theme.s4 - (chip.marked ? glyphText.implicitWidth + Theme.s1 : 0)))
            elide: Text.ElideRight
            text: chip.text
            size: Theme.tFootnote
            compact: true
            weight: Theme.wMedium
            color: chip.ink
        }
    }
    Accessible.role: Accessible.StaticText
    Accessible.name: chip.text
}
