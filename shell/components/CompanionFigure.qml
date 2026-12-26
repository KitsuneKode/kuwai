import QtQuick
import qs.config
import "../services/companionShape.mjs" as Shapes

Item {
    id: figureRoot
    property string pose: "agent_waiting"
    property var figure: Shapes.POSES[pose] || Shapes.POSES.rest
    property var mood: Shapes.MOODS[pose] || Shapes.MOODS.rest
    property real unit: Theme.textScale
    implicitWidth: Shapes.SPAN * unit
    implicitHeight: Shapes.TALL * unit
    readonly property int fine: unit * Screen.devicePixelRatio > 4 ? 18 : 5
    readonly property color back: Qt.alpha(Theme.notchFill, 1)
    readonly property color ink: over(Theme.ink(1), Theme.ink(1).a)
    readonly property color line: over(ink, Theme.contrast ? 0.5 : 0.2)
    readonly property bool spread: figure.o1 > 0.02 || figure.o4 > 0.02
    readonly property var paint: {
        const pale = ink;
        const needs = Theme.lively(Theme.orange);
        const done = Theme.lively(Theme.green);
        const failed = Theme.lively(Theme.red);
        const quiet = Theme.lively(Theme.mint);
        const sound = Theme.lively(Theme.cyan);
        const muted = Theme.lively(Theme.gray);
        const night = Theme.lively(Theme.indigo);
        const star = Theme.lively(Theme.yellow);
        const tones = { pale: pale, needs: needs, done: done, failed: failed, quiet: quiet, sound: sound, muted: muted, night: night, star: star };
        const tone = tones[mood.tone] || pale;
        return {
            base: back, line: line, ear: Theme.both(ink, over(ink, 0.24)), nose: Theme.both(line, ink), slit: Theme.both(back, ink),
            glint: Theme.both(Qt.alpha(back, 0), back), heart: Theme.both(ink, unit > 2 ? back : Qt.alpha(back, 0)),
            eye: tone, tone: tone, pale: pale, needs: needs, done: done, failed: failed, quiet: quiet, sound: sound, muted: muted, night: night, star: star
        };
    }

    function over(c, much) { return Qt.rgba(back.r + (c.r - back.r) * much, back.g + (c.g - back.g) * much, back.b + (c.b - back.b) * much, 1); }
    function pen(points) { return points.concat([points[0]]).map(p => Qt.point(p[0] * unit, p[1] * unit)); }

    Loader {
        x: figureRoot.width / 2
        active: figureRoot.spread
        sourceComponent: FoxParts {
            art: figureRoot
            count: Shapes.FAN_PARTS
            parts: Shapes.fan(figureRoot.figure, figureRoot.fine)
        }
    }
    FoxParts {
        x: figureRoot.width / 2
        art: figureRoot
        count: Shapes.PARTS
        parts: Shapes.parts(figureRoot.figure, figureRoot.mood, figureRoot.fine)
    }
}
