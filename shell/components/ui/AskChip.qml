import QtQuick
import qs.config
import qs.components

Rectangle {
    id: chip
    property string icon: "terminal-window"
    property string text
    property int lines: 3
    property bool dim: false
    readonly property bool cut: body.truncated
    readonly property real linePx: Math.ceil(inkFont.height * body.lineHeight)
    FontMetrics { id: inkFont; font: body.font }
    readonly property color ink: dim ? Theme.textTertiary : Theme.textPrimary

    width: parent ? parent.width : 0
    implicitHeight: Math.max(Theme.sp(28), body.implicitHeight + Theme.s2 * 2)
    height: implicitHeight
    radius: Theme.r1
    color: Theme.wash(1)
    border.width: 1
    border.color: Theme.edge(1)
    Behavior on color { ColorAnimation { duration: Theme.colorMs } }

    Icon {
        id: mark
        x: Theme.s2
        y: Theme.s2 + (body.lineHeight * body.font.pixelSize - height) / 2
        name: chip.icon
        size: Theme.sp(Theme.tFootnote)
        color: chip.dim ? Theme.textTertiary : Theme.textSecondary
    }
    Label {
        id: body
        x: mark.x + mark.width + Theme.s2
        y: Theme.s2
        width: chip.width - x - Theme.s2
        text: chip.text
        font.family: Theme.fontMono
        font.features: Theme.featCode
        size: Theme.tFootnote
        lineHeight: 1.3
        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
        maximumLineCount: chip.lines
        elide: Text.ElideRight
        color: chip.ink
        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
    }
    HoverHandler { id: over }
    Tip { text: chip.text; shown: over.hovered && body.truncated; below: true }
    Accessible.role: Accessible.StaticText
    Accessible.name: chip.text
}
