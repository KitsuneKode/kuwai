import QtQuick
import qs.config
import qs.components
import qs.services
import "../../services/fox.mjs" as M
import "../../services/foxShape.mjs" as Shapes

Item {
    id: stage
    required property var host
    signal home()
    readonly property real unit: host.unit
    readonly property bool still: Theme.reduceMotion || PowerMode.profile === "power-saver"
    property var body: M.create()
    property var figure: M.figureOf(body)
    property var mood: M.moodOf(body)
    readonly property real overlap: host.place === "strip" ? 0 : 1
    property bool moving: false
    property real wasX: 0
    property real wasV: 0
    property real passed: 0

    width: (Shapes.SPAN + 2 * Shapes.SWING) * unit
    height: (Shapes.TALL + Shapes.SWING) * unit + overlap
    clip: true

    function enter(cue) {
        if (!cue) return;
        fade.stop();
        const pin = Fox.staged ? Fox.staged.at : undefined;
        if (pin !== undefined) { body = M.posed(cue.pose, cue.act, -1, host.toward, pin, Fox.staged.leaving === true, cue.lean || 0); publish(); return; }
        if (cue.lean) M.hello(body, cue.lean);
        else M.come(body, cue.pose, still ? "" : cue.act, Pointer.x - host.win.modelData.x < host.win.screenW / 2 ? -1 : 1, cue.pose === "needs" ? host.toward : 0);
        if (!still) { opacity = 1; go(); return; }
        M.rest(body);
        publish();
        fade.from = opacity < 1 ? opacity : 0;
        fade.to = 1;
        fade.duration = Theme.enterMs;
        fade.start();
        if (cue.act === "finish") linger.restart();
    }
    function exit() {
        if (still) {
            fade.from = opacity;
            fade.to = 0;
            fade.duration = Theme.exitMs;
            fade.start();
            return;
        }
        M.leave(body);
        go();
    }
    function go() {
        if (!moving) { wasX = host.anchorX; wasV = 0; }
        moving = true;
    }
    function publish() {
        figure = M.figureOf(body);
        mood = M.moodOf(body);
    }
    function tick(dt) {
        if (!(dt > 0)) return;
        const v = (host.anchorX - wasX) / dt, push = (v - wasV) / dt / (30 * unit);
        wasX = host.anchorX;
        wasV = v;
        M.step(body, dt, push);
        if (body.still || !M.poised(body)) publish();
        if (M.finished(body)) Fox.drop();
        if (M.gone(body)) { moving = false; home(); return; }
        if (body.still) moving = false;
    }
    FrameAnimation { running: stage.moving && !stage.still; onTriggered: stage.tick(Math.min(frameTime, 0.05)) }
    NumberAnimation {
        id: fade
        target: stage; property: "opacity"
        easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut
        onFinished: if (to === 0) stage.home()
    }
    Timer { id: linger; interval: Theme.copiedMs; onTriggered: Fox.drop() }

    Connections {
        target: stage.host
        function onAnchorXChanged() { if (!stage.moving && !stage.still) stage.go(); }
    }
    Component.onCompleted: if (!still) Pointer.want()
    Component.onDestruction: if (!still) Pointer.unwant()
    Connections {
        target: stage.still ? null : Pointer
        function onTChanged() {
            const w = stage.host.win, dx = Pointer.x - w.modelData.x - (w.screenW - w.width) / 2 - stage.host.anchorX;
            const force = M.breeze(Pointer.vx, stage.passed, dx, Pointer.y - w.modelData.y - stage.host.lip - Shapes.TALL / 2 * stage.unit, 90 * stage.unit);
            stage.passed = dx;
            if (!force || !stage.body.out) return;
            M.turn(stage.body, dx);
            M.gust(stage.body, force);
            if (!stage.body.still) stage.go();
        }
    }

    Item {
        anchors.fill: parent
        opacity: Theme.notchFill.a
        layer.enabled: true
        layer.smooth: true
        FoxFigure {
            x: Shapes.SWING * stage.unit
            y: stage.overlap
            unit: stage.unit
            figure: stage.figure
            mood: stage.mood
        }
    }
}
