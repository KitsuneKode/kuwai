// "Borealis": theme-tinted aurora curtains over a night sky and two ridges,
// rendered by one lightweight shader (shaders/borealis.frag) at 15 fps with no
// offscreen FBOs or particle loops. Reduced motion holds a still frame.
import QtQuick
import qs.config
import qs.services

Item {
    id: scene
    property bool running: true
    property bool soft: true
    readonly property bool moving: running && visible && !Theme.reduceMotion && !Saver.screensOff
    readonly property var pal: Theme.borealisPalette
    readonly property real period: 3600
    property real t: Math.random() * 120

    function tone(shift, light) {
        const a = Theme.accent;
        const h = a.hslHue >= 0 ? a.hslHue : Theme.borealisFallbackHue;
        return Qt.hsla((h + shift + 1) % 1, Math.max(a.hslSaturation, Theme.borealisMinSat), light, 1);
    }

    ShaderEffect {
        anchors.fill: parent
        property color sky0: scene.pal.sky[0]
        property color sky1: scene.pal.sky[1]
        property color sky2: scene.pal.sky[2]
        property color c0: scene.tone(0.00, 0.55)
        property color c1: scene.tone(0.09, 0.52)
        property color c2: scene.tone(-0.08, 0.50)
        property color farRidge: scene.pal.farRidge
        property color nearRidge: scene.pal.ridge
        property color rimCol: scene.pal.rim
        property color starCol: scene.pal.star
        property vector2d size: Qt.vector2d(width, height)
        property real t: scene.t
        fragmentShader: Qt.resolvedUrl("../../shaders/borealis.frag.qsb")
    }

    Timer {
        interval: Theme.saverFrameMs; repeat: true
        running: scene.moving
        onTriggered: scene.t = (scene.t + interval / 1000) % scene.period
    }
}
