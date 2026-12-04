import QtQuick
import QtQuick.Shapes
import qs.config

Shape {
    id: bolt
    property real size: Theme.sp(Theme.batteryH)
    property color color: Theme.textPrimary
    readonly property real w: Math.round(size * 0.62)
    width: w
    height: size
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
        strokeWidth: -1
        fillColor: bolt.color
        PathPolyline {
            path: [
                Qt.point(bolt.w * 0.66, 0),
                Qt.point(bolt.w * 0.02, bolt.size * 0.58),
                Qt.point(bolt.w * 0.46, bolt.size * 0.58),
                Qt.point(bolt.w * 0.34, bolt.size),
                Qt.point(bolt.w * 0.98, bolt.size * 0.42),
                Qt.point(bolt.w * 0.54, bolt.size * 0.42),
                Qt.point(bolt.w * 0.66, 0)
            ]
        }
    }
}
