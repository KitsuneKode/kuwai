import QtQuick
import QtQuick.Shapes
import qs.config

Shape {
    id: shape
    required property var art
    property int count: 0
    property var parts: []
    preferredRendererType: Shape.CurveRenderer

    function paint(facet) {
        if (!facet || facet.role === "echo") return "transparent";
        if (facet.role === "base") return Qt.alpha(Theme.cutout, facet.alpha);
        if (facet.role === "tone") return Qt.alpha(art.mood, facet.alpha);
        const ink = Theme.ink(1), g = facet.glow;
        return Qt.rgba(ink.r + (art.mood.r - ink.r) * g, ink.g + (art.mood.g - ink.g) * g, ink.b + (art.mood.b - ink.b) * g, ink.a * facet.alpha);
    }

    Instantiator {
        model: shape.count
        delegate: ShapePath {
            required property int index
            readonly property var facet: shape.parts[index] || null
            fillColor: shape.paint(facet)
            strokeColor: !facet || !facet.line ? "transparent" : facet.role === "echo" ? Qt.alpha(shape.art.mood, facet.alpha) : Theme.cutout
            strokeWidth: facet && facet.line ? facet.line * shape.art.unit : -1
            joinStyle: ShapePath.RoundJoin
            PathPolyline { path: facet ? shape.art.pen(facet.points.concat([facet.points[0]])) : [] }
        }
        onObjectAdded: (i, path) => shape.data.push(path)
    }
}
