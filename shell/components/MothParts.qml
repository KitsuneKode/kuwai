import QtQuick
import QtQuick.Shapes
import qs.config

Shape {
    id: shape
    required property var art
    property int count: 0
    property real rim: 0
    property var parts: []
    preferredRendererType: Shape.CurveRenderer

    Instantiator {
        model: shape.count
        delegate: ShapePath {
            required property int index
            readonly property var part: shape.parts[index] || null
            fillColor: !part ? "transparent" : shape.rim > 0 ? shape.art.back : shape.art.paint[part.role]
            strokeColor: shape.rim > 0 ? shape.art.back : "transparent"
            strokeWidth: shape.rim > 0 ? shape.rim : -1
            joinStyle: ShapePath.RoundJoin
            PathPolyline { path: part ? shape.art.pen(part.points) : [] }
        }
        onObjectAdded: (i, path) => shape.data.push(path)
    }
}
