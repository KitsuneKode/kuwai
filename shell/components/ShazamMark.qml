import QtQuick
import qs.config

Item {
    id: mark
    property real size: Theme.sp(Theme.glyphL)
    property color color: Theme.blueFill
    property color ink: Theme.contrastInk(color)
    property bool badge: true
    width: size
    height: size
    Accessible.ignored: true

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: mark.badge ? mark.ink : mark.color
    }
    Image {
        anchors.fill: parent
        source: mark.visible ? "../assets/brands/shazam.svg" : ""
        sourceSize: Qt.size(mark.size * 2, mark.size * 2)
    }
}
