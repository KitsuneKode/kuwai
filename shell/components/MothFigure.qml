import QtQuick
import qs.config
import "mothShape.mjs" as Shapes

Item {
    id: moth
    property var figure: Shapes.POSES.rest
    property var mood: Shapes.MOODS.rest
    property real reach: 0
    property real unit: Theme.textScale
    readonly property color ink: Theme.ink(1)
    readonly property color back: Theme.cutout
    readonly property var paint: ({
        ink: ink, base: back, tone: mood.tone === "needs" ? Theme.caution : mood.tone === "done" ? Theme.positive : ink,
        shade: Qt.rgba(back.r + (ink.r - back.r) * 0.62, back.g + (ink.g - back.g) * 0.62, back.b + (ink.b - back.b) * 0.62, 1)
    })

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
        count: Shapes.PARTS
        parts: Shapes.parts(moth.figure, moth.mood, moth.reach)
    }
}
