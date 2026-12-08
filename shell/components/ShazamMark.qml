import QtQuick
import QtQuick.Shapes
import qs.config

Item {
    id: mark
    property real size: Theme.sp(Theme.glyphL)
    property color color: Theme.blueFill
    property color ink: Theme.contrastInk(color)
    property bool badge: true
    readonly property real unit: size / 24
    width: size
    height: size
    Accessible.ignored: true

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        visible: mark.badge
        color: mark.color
    }
    Shape {
        width: 24
        height: 24
        scale: mark.unit
        transformOrigin: Item.TopLeft
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: mark.badge ? mark.ink : mark.color
            strokeWidth: 2.4
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: "M 15.8 7.6 C 14.2 5.9 10.6 5.9 9.4 7.9 C 8.3 9.8 9.9 11.3 12.6 11.8" }
        }
        ShapePath {
            strokeColor: mark.badge ? mark.ink : mark.color
            strokeWidth: 2.4
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: "M 11.4 12.2 C 14.1 12.7 15.7 14.2 14.6 16.1 C 13.4 18.1 9.8 18.1 8.2 16.4" }
        }
    }
}
