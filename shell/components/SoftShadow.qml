import QtQuick

Item {
    id: shadow
    required property color color
    required property real radius
    required property real blur
    property real spread: 0
    property point offset

    ShaderEffect {
        readonly property real margin: shadow.blur + shadow.spread
        x: shadow.offset.x - margin
        y: shadow.offset.y - margin
        width: shadow.width + 2 * margin
        height: shadow.height + 2 * margin
        readonly property vector2d size: Qt.vector2d(width, height)
        readonly property real radius: Math.max(0, shadow.radius + shadow.spread)
        readonly property real blur: shadow.blur
        readonly property color tint: shadow.color
        fragmentShader: Qt.resolvedUrl("../shaders/softshadow.frag.qsb")
    }
}
