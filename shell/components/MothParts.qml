import QtQuick
import QtQuick.Shapes
import qs.config

Shape {
    id: shape
    required property var art
    property int count: 0
    property var parts: []
    preferredRendererType: Shape.CurveRenderer

    Instantiator {
        model: shape.count
        delegate: ShapePath {
            required property int index
            readonly property var part: shape.parts[index] || null
            fillColor: part ? shape.art.paint[part.role] : "transparent"
            strokeColor: "transparent"
            strokeWidth: -1
            PathPolyline { path: part ? shape.art.pen(part.points) : [] }
        }
        onObjectAdded: (i, path) => shape.data.push(path)
    }
}
