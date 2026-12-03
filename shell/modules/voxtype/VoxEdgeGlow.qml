import QtQuick
import qs.config
import "voxRing.mjs" as VoxRing

Item {
    id: glow
    readonly property bool wordless: true
    required property var box
    required property bool shown
    required property bool still
    required property real gx
    required property real gy
    required property real gw
    required property real gh
    required property int inset
    required property real cornerRadius
    required property var paint
    required property real level
    required property real onset
    required property real commandSweep
    required property real writeSweep
    required property bool writingSweep
    required property bool light
    required property color tint
    required property color tint2

    readonly property real winX: gx + inset
    readonly property real winY: gy + inset
    readonly property real winW: Math.max(0, gw - inset * 2)
    readonly property real winH: Math.max(0, gh - inset * 2)
    readonly property var zone: VoxRing.edgeZone(winW, winH)
    readonly property real riseNow: paint.breathes ? paint.riseMin + (paint.riseMax - paint.riseMin) * level : paint.riseRest
    readonly property real brightNow: paint.breathes ? paint.brightMin + (paint.brightMax - paint.brightMin) * level : paint.brightRest
    readonly property color sweepCore: Qt.lighter(tint, light ? 1.15 : 1.45)

    x: Math.round(winX)
    y: Math.round(winY + winH - zone.zoneH)
    width: Math.round(winW)
    height: Math.round(zone.zoneH)
    opacity: shown ? 1 : 0
    visible: opacity > 0.01 && width > 0 && height > 0
    Behavior on opacity { NumberAnimation { duration: glow.shown ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

    ShaderEffect {
        anchors.fill: parent
        visible: glow.visible
        property vector2d size: Qt.vector2d(width, height)
        property real radius: glow.cornerRadius
        property real bandHeight: glow.zone.bandH
        property real sideDepth: glow.zone.sideW
        property real rise: glow.riseNow
        property real brightness: glow.brightNow
        property real level: glow.paint.breathes ? glow.level : 0
        property real onset: glow.paint.breathes ? glow.onset : 0
        property real sweep: glow.paint.sweep && !glow.writingSweep ? glow.commandSweep : 0
        property real sweepAlpha: glow.paint.sweep && !glow.writingSweep ? 1 : 0
        property real contrast: Theme.contrast ? 1 : 0
        property real light: glow.light ? 1 : 0
        property color tint: glow.tint
        Behavior on tint { ColorAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        property color tint2: glow.tint2
        Behavior on tint2 { ColorAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        fragmentShader: Qt.resolvedUrl("../../shaders/voxedge.frag.qsb")
    }

    Item {
        id: sweepTrack
        readonly property real margin: Math.min(glow.cornerRadius * 0.5, glow.width * 0.1)
        readonly property real eased: glow.writeSweep * glow.writeSweep * (3 - 2 * glow.writeSweep)
        visible: glow.visible && glow.writingSweep && glow.writeSweep > 0.001 && glow.writeSweep < 0.999
        x: margin
        y: glow.height - height
        width: Math.max(0, glow.width - margin * 2)
        height: 10
        clip: true

        Rectangle {
            readonly property real barW: Math.max(96, sweepTrack.width * 0.32)
            width: barW
            height: 3
            y: sweepTrack.height - height
            x: -barW + (sweepTrack.width + barW) * sweepTrack.eased
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Qt.alpha(glow.sweepCore, 0) }
                GradientStop { position: 0.5; color: Qt.alpha(glow.sweepCore, 0.92) }
                GradientStop { position: 1.0; color: Qt.alpha(glow.sweepCore, 0) }
            }
        }
        Rectangle {
            readonly property real barW: Math.max(120, sweepTrack.width * 0.36)
            width: barW
            height: sweepTrack.height
            y: 0
            x: -barW + (sweepTrack.width + barW) * sweepTrack.eased
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Qt.alpha(glow.sweepCore, 0) }
                GradientStop { position: 0.5; color: Qt.alpha(glow.sweepCore, 0.28) }
                GradientStop { position: 1.0; color: Qt.alpha(glow.sweepCore, 0) }
            }
        }
    }
}
