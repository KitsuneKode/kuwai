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

    readonly property bool plain: !duo && !(usePhosphor && turned)
    IconGlyph {
        anchors.fill: parent
        visible: icon.plain
        text: !icon.plain ? "" : icon.usePhosphor ? Icons.glyph(icon.resolvedName, "r") : icon.nerd
        font.family: icon.usePhosphor ? icon.family : Theme.fontGlyph
        font.pixelSize: icon.size
        color: icon.color
        opacity: !icon.usePhosphor || icon.effectiveStyle === "fill" ? 1 : 1 - icon.k
    }
    Loader {
        active: !icon.plain || (icon.usePhosphor && icon.effectiveStyle !== "fill" && (icon.active || icon.k > 0.001))
        anchors.fill: parent
        sourceComponent: IconArt { host: icon }
    }
}
