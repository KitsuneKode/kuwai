import QtQuick
import qs.config
import "../../services/voxRing.mjs" as VoxRing

Item {
    id: edge
    readonly property bool wordless: true
    required property var box
    required property var frame
    required property bool shown
    required property string look
    required property real gx
    required property real gy
    required property real gw
    required property real gh
    required property var paint
    required property real level
    required property real crest
    required property vector4d hist0
    required property vector4d hist1
    required property real phase
    required property real orbit
    required property real glide
    required property var source
    required property real sweep
    required property bool light
    required property color tint
    required property color tint2
    required property color tint3
    required property var hole
    required property var hole2

    readonly property bool framed: !!box && !!frame
    readonly property real fx: framed ? gx + frame.x - box.x : 0
    readonly property real fy: framed ? gy + frame.y - box.y : 0
    readonly property real fw: framed ? Math.max(0, gw + frame.w - box.w) : 0
    readonly property real fh: framed ? Math.max(0, gh + frame.h - box.h) : 0
    readonly property real outer: (framed ? Math.min(paint.reach, frame.spill) : 0) + 2
    readonly property real inner: framed ? frame.inner : 0
    readonly property real bend: framed ? VoxRing.edgeRound(frame.radius, fw, fh) : 0
    readonly property real start: framed ? VoxRing.edgeSource(source, fw, fh, bend) : 0
    readonly property real depth: outer + inner
    readonly property real brightNow: paint.breathes ? paint.glowMin + (paint.glowMax - paint.glowMin) * level : paint.glowRest
    readonly property int styleIndex: Math.max(0, VoxRing.EDGE_STYLES.indexOf(look))

    x: Math.round(fx - outer)
    y: Math.round(fy - outer)
    width: Math.round(fw + outer * 2)
    height: Math.round(fh + outer * 2)
    opacity: shown && framed ? 1 : 0
    visible: opacity > 0.01 && fw > 0 && fh > 0
    Behavior on opacity { NumberAnimation { duration: edge.shown ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

    component Strip: ShaderEffect {
        visible: edge.visible && width > 0 && height > 0
        property vector2d size: Qt.vector2d(width, height)
        property vector2d origin: Qt.vector2d(edge.x + x - edge.fx - edge.fw / 2, edge.y + y - edge.fy - edge.fh / 2)
        property vector2d frame: Qt.vector2d(edge.fw, edge.fh)
        property real radius: edge.framed ? edge.frame.radius : 0
        property real bend: edge.bend
        property real border: edge.framed ? edge.frame.border : 0
        property real veil: edge.inner
        property real spill: edge.outer - 2
        property real start: edge.start
        property real tap: VoxRing.EDGE_TAP_PX
        property real style: edge.styleIndex
        property real bright: edge.brightNow
        property real level: edge.paint.breathes ? edge.level : 0
        property real crest: edge.paint.breathes ? edge.crest : 0
        property real wave: edge.paint.wave ? 1 : 0
        property real phase: edge.phase
        property real orbit: edge.orbit
        property real glide: edge.paint.wave ? edge.glide : 0
        property real sweep: edge.sweep
        property real contrast: Theme.contrast ? 1 : 0
        property real light: edge.light ? 1 : 0
        property vector4d hist0: edge.paint.wave ? edge.hist0 : Qt.vector4d(0, 0, 0, 0)
        property vector4d hist1: edge.paint.wave ? edge.hist1 : Qt.vector4d(0, 0, 0, 0)
        property vector4d hole: edge.hole ? Qt.vector4d(edge.hole.x - edge.fx - edge.fw / 2, edge.hole.y - edge.fy - edge.fh / 2, edge.hole.w, edge.hole.h) : Qt.vector4d(-1, -1, 0, 0)
        property vector4d hole2: edge.hole2 ? Qt.vector4d(edge.hole2.x - edge.fx - edge.fw / 2, edge.hole2.y - edge.fy - edge.fh / 2, edge.hole2.w, edge.hole2.h) : Qt.vector4d(-1, -1, 0, 0)
        property color tint: edge.tint
        Behavior on tint { ColorAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        property color tint2: edge.tint2
        Behavior on tint2 { ColorAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        property color tint3: edge.tint3
        Behavior on tint3 { ColorAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        fragmentShader: Qt.resolvedUrl("../../shaders/voxedge.frag.qsb")
    }

    Strip { x: 0; y: 0; width: edge.width; height: edge.depth }
    Strip { x: 0; y: edge.height - height; width: edge.width; height: edge.depth }
    Strip { x: 0; y: edge.depth; width: edge.depth; height: Math.max(0, edge.height - edge.depth * 2) }
    Strip { x: edge.width - width; y: edge.depth; width: edge.depth; height: Math.max(0, edge.height - edge.depth * 2) }
}
