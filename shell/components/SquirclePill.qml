import QtQuick
import qs.config

ShaderEffect {
    id: pill
    property real radius: Math.min(height, width) * 0.42
    property real spread: 4
    property color fill: Theme.glassIsland
    property color tone: "transparent"
    property real aura: 0
    property real edgeBoost: 0
    property real foot: Theme.pillFoot
    property real ring: Theme.pillRing
    readonly property vector2d size: Qt.vector2d(width, height)
    visible: width > 2 && height > 2
    blending: true
    fragmentShader: Qt.resolvedUrl("../shaders/squirclepill.frag.qsb")
}
