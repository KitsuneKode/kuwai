// "Dusk": twilight sky, moon halo, staggered drifting clouds, shooting star,
// hills, town with warm blinking windows, and wind-carried petals — rendered by
// one lightweight shader (shaders/dusk.frag) at 15 fps with no offscreen FBOs
// or particle loops. Reduced motion holds a still frame.
import QtQuick
import qs.config
import qs.services

Item {
    id: scene
    property bool running: true
    readonly property bool moving: running && !Theme.reduceMotion && visible && !Saver.screensOff
    readonly property var pal: Theme.duskPalette
    readonly property real period: 3600
    property real t: Math.random() * 120

    ShaderEffect {
        anchors.fill: parent
        property color sky0: scene.pal.sky[0]
        property color sky1: scene.pal.sky[1]
        property color sky2: scene.pal.sky[2]
        property color sky3: scene.pal.sky[3]
        property color sky4: scene.pal.sky[4]
        property color sky5: scene.pal.sky[5]
        property color starCol: scene.pal.star
        property color haloCol: scene.pal.halo
        property color moonTop: scene.pal.moonTop
        property color moonBot: scene.pal.moonBottom
        property color cloud0: scene.pal.clouds[0]
        property color cloud1: scene.pal.clouds[1]
        property color cloud2: scene.pal.clouds[2]
        property color meteorCol: scene.pal.meteor
        property color farHills: scene.pal.farHills
        property color midHills: scene.pal.midHills
        property color townCol: scene.pal.town
        property color groundCol: scene.pal.ground
        property color winCol: scene.pal.window
        property vector2d size: Qt.vector2d(width, height)
        property real t: scene.t
        fragmentShader: Qt.resolvedUrl("../../shaders/dusk.frag.qsb")
    }

    Timer {
        interval: Theme.saverFrameMs; repeat: true
        running: scene.moving
        onTriggered: scene.t = (scene.t + interval / 1000) % scene.period
    }
}
