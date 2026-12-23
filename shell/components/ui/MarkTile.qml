import QtQuick
import qs.config
import qs.components
import "../../services/tileMarks.mjs" as Marks

Item {
    id: tile
    property string icon: ""
    property string letter: ""
    property string tone: "graphite"
    property int size: Theme.rowMark
    readonly property color toneFill: letter && !Theme.contrast ? Qt.darker(Theme.tileTone(tone), 1.25) : Theme.tileTone(tone)
    property color fill: toneFill
    readonly property bool bold: Marks.isLine(icon)

    implicitWidth: size
    implicitHeight: size
    Accessible.ignored: true

    ShaderEffect {
        anchors.fill: parent
        readonly property vector2d size: Qt.vector2d(width, height)
        readonly property real corner: Theme.tileCorner
        readonly property real hair: 1 / Theme.pixelRatio(tile)
        readonly property color tone: tile.fill
        readonly property real light: Theme.contrast ? 0 : 1
        readonly property real rim: Theme.contrast ? 0.6 : 0
        fragmentShader: Qt.resolvedUrl("../../shaders/marktile.frag.qsb")
    }
    IconGlyph {
        anchors.fill: parent
        text: tile.letter || (tile.icon ? Icons.glyph(tile.icon, "r") : "")
        font.family: tile.letter ? Theme.roundedFamily(Theme.wSemibold) : tile.bold ? "Phosphor-Bold" : "Phosphor-Fill"
        font.weight: tile.letter ? Theme.wSemibold : Font.Normal
        font.pixelSize: Math.round(tile.size * (tile.letter ? Theme.tileLetter : tile.bold ? Theme.tileLine : Theme.tileGlyph))
        color: Theme.tileInk
    }
}
