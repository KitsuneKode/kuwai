import QtQuick
import qs.config

Loader {
    id: art
    required property Item host
    sourceComponent: host.duo ? duotone : host.turned ? turnedGlyph : fill
    Component {
        id: fill
        IconGlyph {
            text: Icons.glyph(art.host.resolvedName, "r")
            font.family: "Phosphor-Fill"; font.pixelSize: art.host.size
            color: art.host.color
            opacity: art.host.k
        }
    }
    Component {
        id: duotone
        Item {
            IconGlyph {
                anchors.fill: parent
                text: Icons.glyph(art.host.resolvedName, "db")
                font.family: "Phosphor-Duotone"; font.pixelSize: art.host.size
                color: art.host.color
                opacity: 0.2 + 0.8 * art.host.k
            }
            IconGlyph {
                anchors.fill: parent
                text: Icons.glyph(art.host.resolvedName, "df")
                font.family: "Phosphor-Duotone"; font.pixelSize: art.host.size
                color: art.host.color
                opacity: 1 - 0.35 * art.host.k
            }
        }
    }
    Component {
        id: turnedGlyph
        Item {
            readonly property real capH: art.host.size
            readonly property rect inkBox: Qt.rect((width - art.host.size * art.host.ink.width) / 2, (height - art.host.size * art.host.ink.height) / 2,
                                                   art.host.size * art.host.ink.width, art.host.size * art.host.ink.height)
            IconGlyph {
                anchors.fill: parent
                text: Icons.glyph(art.host.resolvedName, "r")
                font.family: art.host.family; font.pixelSize: art.host.size
                renderType: Text.CurveRendering
                rotation: art.host.turn
                color: art.host.color
            }
        }
    }
}
