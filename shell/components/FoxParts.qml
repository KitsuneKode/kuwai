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
            readonly property color tint: part && part.points.length ? shape.art.paint[part.role] || "transparent" : "transparent"
            fillColor: tint
            fillRule: ShapePath.WindingFill
            strokeColor: part && part.wide > 0 ? tint : "transparent"
            strokeWidth: part && part.wide > 0 ? 2 * part.wide * shape.art.unit : -1
            joinStyle: ShapePath.RoundJoin
            PathPolyline { path: part && part.points.length ? shape.art.pen(part.points) : [] }
        }
        onObjectAdded: (i, path) => shape.data.push(path)
    }
}
