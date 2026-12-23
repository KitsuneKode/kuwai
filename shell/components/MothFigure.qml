import QtQuick
import qs.config
import "../services/mothShape.mjs" as Shapes

Item {
    id: moth
    property var figure: Shapes.POSES.rest
    property var mood: Shapes.MOODS.rest
    property real reach: 0
    property real unit: Theme.textScale
    property real rim: 0
    readonly property color back: Theme.cutout
    readonly property color ink: over(Theme.ink(1), Theme.ink(1).a)
    readonly property var parts: Shapes.parts(figure, mood, reach)
    readonly property var paint: ({
        ink: ink, base: back, tone: mood.tone === "needs" ? Theme.caution : mood.tone === "done" ? Theme.positive : ink,
        shade: over(ink, 0.62)
    })

    function over(c, much) { return Qt.rgba(back.r + (c.r - back.r) * much, back.g + (c.g - back.g) * much, back.b + (c.b - back.b) * much, 1); }
    function pen(points) { return points.concat([points[0]]).map(p => Qt.point(p[0] * unit, p[1] * unit)); }

    Loader {
        x: -width / 2
        y: -height / 2
        width: Shapes.ECHO_SPAN * moth.unit
        height: width
        active: moth.figure.spark > 0
        sourceComponent: Item {
            opacity: Shapes.ECHO_ALPHA * moth.figure.spark
            layer.enabled: true
            layer.smooth: true
            layer.samples: 4
            MothParts {
                x: parent.width / 2
                y: parent.height / 2
                art: moth
                count: Shapes.ECHO_PARTS
                parts: Shapes.echo(moth.figure.spark, moth.figure.tilt)
            }
        }
    }
    MothParts {
        art: moth
        visible: moth.rim > 0
        rim: moth.rim * moth.unit
        count: moth.rim > 0 ? Shapes.RIMS : 0
        parts: moth.rim > 0 ? moth.parts.filter(p => p.role === "ink" || p.role === "shade") : []
    }
    MothParts {
        art: moth
        count: Shapes.PARTS
        parts: moth.parts
    }
}
