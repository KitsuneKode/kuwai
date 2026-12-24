import QtQuick
import qs.config
import "../services/foxShape.mjs" as Shapes

Item {
    id: fox
    property string pose: "rest"
    property var figure: Shapes.POSES[pose]
    property var mood: Shapes.MOODS[pose]
    property real unit: Theme.textScale
    implicitWidth: Shapes.SPAN * unit
    implicitHeight: Shapes.TALL * unit
    readonly property int fine: unit * Screen.devicePixelRatio > 4 ? 18 : 5
    readonly property color back: Qt.alpha(Theme.notchFill, 1)
    readonly property color ink: over(Theme.ink(1), Theme.ink(1).a)
    readonly property color line: over(ink, Theme.contrast ? 0.5 : 0.2)
    readonly property bool spread: figure.o1 > 0.02 || figure.o4 > 0.02
    readonly property var paint: {
        const pale = ink, needs = Theme.lively(Theme.orange), done = Theme.lively(Theme.green);
        const tone = ({ needs: needs, done: done })[mood.tone] || pale;
        return {
            base: back, line: line, ear: Theme.both(ink, over(ink, 0.24)), nose: Theme.both(line, ink), slit: Theme.both(back, ink),
            glint: Theme.both(Qt.alpha(back, 0), back), heart: Theme.both(ink, unit > 2 ? back : Qt.alpha(back, 0)), eye: tone, tone: tone, pale: pale, needs: needs, done: done
        };
    }

    function over(c, much) { return Qt.rgba(back.r + (c.r - back.r) * much, back.g + (c.g - back.g) * much, back.b + (c.b - back.b) * much, 1); }
    function pen(points) { return points.concat([points[0]]).map(p => Qt.point(p[0] * unit, p[1] * unit)); }

    Loader {
        x: fox.width / 2
        active: fox.spread
        sourceComponent: FoxParts {
            art: fox
            count: Shapes.FAN_PARTS
            parts: Shapes.fan(fox.figure, fox.fine)
        }
    }
    FoxParts {
        x: fox.width / 2
        art: fox
        count: Shapes.PARTS
        parts: Shapes.parts(fox.figure, fox.mood, fox.fine)
    }
}
