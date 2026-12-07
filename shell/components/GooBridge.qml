import QtQuick
import Quickshell.Services.UPower
import qs.config

ShaderEffect {
    id: goo
    property real bridge: 0
    property bool dropHot: false
    property bool held: false
    property bool decorative: true
    property rect notch: Qt.rect(0, 0, 0, 0)
    property real radius: Theme.r3
    property real ear: 0
    property real full: 0
    property rect blob: Qt.rect(0, 0, 0, 0)
    property real blobRadius: Theme.r3
    property real reach: Theme.s5 * 2
    property real blobOwn: 0
    property color fill: Theme.glassIsland
    property color edge: Theme.edge(1)
    readonly property vector2d size: Qt.vector2d(width, height)
    readonly property vector4d notchRect: Qt.vector4d(notch.x, notch.y, notch.width, notch.height)
    readonly property vector4d blobRect: Qt.vector4d(blob.x, blob.y, blob.width, blob.height)
    readonly property bool onBattery: UPower.onBattery
    readonly property bool allowed: !decorative || (!Theme.reduceMotion && !onBattery)
    readonly property bool moving: (bridge > 0.01 && bridge < 0.99) || dropHot || (held && bridge > 0.01)
    visible: width > 2 && height > 2 && allowed && moving
    blending: true
    fragmentShader: Qt.resolvedUrl("../shaders/goobridge.frag.qsb")
}
