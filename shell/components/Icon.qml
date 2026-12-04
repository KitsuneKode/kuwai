// An icon from Phosphor (1,530 of them; phosphoricons.com for names). Auto
// is bold at 16px and smaller, regular above it; heroes pass duotone for the
// two-tone look. `active` is its one animation, a state change, not
// decoration: the fill rises to full and the outline steps back, 160 ms.
//
//   Icon { name: "bell" }                       size-aware, 16 px, the text colour
//   Icon { name: "wifi-high"; active: on; color: Theme.accent }
//   Icon { name: "gear"; style: "regular" }     auto · regular · bold · fill · duotone
import QtQuick
import qs.config

Item {
    id: icon
    property string name: ""
    property string nerd: ""
    property string style: "auto"
    property int size: Theme.glyphS
    property color color: Theme.textPrimary
    property bool active: false
    property real turn: 0
    property size ink: Qt.size(1, 1)
    readonly property bool turned: turn % 360 !== 0

    implicitWidth: size
    implicitHeight: size
    readonly property string resolvedName: name !== "" ? name : nerd === "" ? "" : nerd.codePointAt(0) >= 0xe000 ? Icons.phosphorForNerd(nerd.codePointAt(0)) : nerd
    readonly property bool usePhosphor: resolvedName !== ""
    readonly property string effectiveStyle: style === "auto" ? ((size / Theme.textScale) <= 16 ? "bold" : "regular") : style
    readonly property bool duo: usePhosphor && effectiveStyle === "duotone" && Icons.glyph(resolvedName, "df") !== ""
    readonly property string family: ({ regular: "Phosphor", bold: "Phosphor-Bold", fill: "Phosphor-Fill" })[effectiveStyle] || "Phosphor"
    property real k: active ? 1 : 0
    Behavior on k { NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

    Loader {
        active: icon.duo
        anchors.fill: parent
        sourceComponent: IconGlyph {
            text: Icons.glyph(icon.resolvedName, "db")
            font.family: "Phosphor-Duotone"; font.pixelSize: icon.size
            color: icon.color
            opacity: 0.2 + 0.8 * icon.k
        }
    }
    Loader {
        active: icon.duo
        anchors.fill: parent
        sourceComponent: IconGlyph {
            text: Icons.glyph(icon.resolvedName, "df")
            font.family: "Phosphor-Duotone"; font.pixelSize: icon.size
            color: icon.color
            opacity: 1 - 0.35 * icon.k
        }
    }
    Loader {
        active: icon.usePhosphor && !icon.duo && !icon.turned
        anchors.fill: parent
        sourceComponent: IconGlyph {
            text: Icons.glyph(icon.resolvedName, "r")
            font.family: icon.family; font.pixelSize: icon.size
            color: icon.color
            opacity: icon.effectiveStyle === "fill" ? 1 : 1 - icon.k
        }
    }
    Loader {
        active: icon.usePhosphor && !icon.duo && icon.turned
        anchors.fill: parent
        readonly property real capH: icon.size
        readonly property rect inkBox: Qt.rect((width - icon.size * icon.ink.width) / 2, (height - icon.size * icon.ink.height) / 2,
                                               icon.size * icon.ink.width, icon.size * icon.ink.height)
        sourceComponent: IconGlyph {
            text: Icons.glyph(icon.resolvedName, "r")
            font.family: icon.family; font.pixelSize: icon.size
            renderType: Text.CurveRendering
            rotation: icon.turn
            color: icon.color
        }
    }
    Loader {
        active: icon.usePhosphor && !icon.duo && !icon.turned && icon.effectiveStyle !== "fill" && (icon.active || icon.k > 0.001)
        anchors.fill: parent
        sourceComponent: IconGlyph {
            text: Icons.glyph(icon.resolvedName, "r")
            font.family: "Phosphor-Fill"; font.pixelSize: icon.size
            color: icon.color
            opacity: icon.k
        }
    }
    Loader {
        active: !icon.usePhosphor && icon.nerd !== ""
        anchors.fill: parent
        sourceComponent: IconGlyph {
            text: icon.nerd
            font.family: Theme.fontGlyph; font.pixelSize: icon.size
            color: icon.color
        }
    }
}
