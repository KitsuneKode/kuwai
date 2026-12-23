import QtQuick
import qs.config
import qs.components
import qs.services
import "../../components/moth.mjs" as M
import "../../components/mothShape.mjs" as Shapes

Item {
    id: stage
    required property var host
    signal home()
    readonly property real unit: host.unit
    readonly property bool still: Theme.reduceMotion || PowerMode.profile === "power-saver"
    readonly property var body: M.create()
    property var figure: M.figureOf(body)
    property var mood: M.moodOf(body)
    property real depth: M.hidden()
    property real reach: 0
    property bool moving: false
    property real wasX: 0
    property real wasV: 0

    x: Math.round(host.anchorX) - width / 2
    y: host.lip
    width: Shapes.ECHO_SPAN * unit
    height: Shapes.TALL * unit
    clip: true

    function enter(cue) {
        if (!cue) return;
        fade.stop();
        M.come(body, cue.pose, still ? "" : cue.act, Pointer.x - host.win.modelData.x < host.win.screenW / 2 ? -1 : 1);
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
        depth = body.depth.x;
        reach = body.pose === "peek" ? 0 : Math.max(0, depth);
    }
    function tick(dt) {
        if (!(dt > 0)) return;
        const v = (host.anchorX - wasX) / dt, push = (v - wasV) / dt / (30 * unit);
        wasX = host.anchorX;
        wasV = v;
        M.step(body, dt, push);
        publish();
        if (M.finished(body)) Moth.drop();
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
    Timer { id: linger; interval: Theme.copiedMs; onTriggered: Moth.drop() }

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
            const near = Math.hypot(dx, Pointer.y - w.modelData.y - stage.host.lip - stage.height / 2);
            if (near > 90 * stage.unit || !stage.body.out) return;
            M.turn(stage.body, dx);
            M.gust(stage.body, Pointer.vx / 260 * (1 - near / (90 * stage.unit)));
            if (!stage.body.still) stage.go();
        }
    }

    MothFigure {
        x: stage.width / 2
        y: stage.depth * stage.unit
        unit: stage.unit
        figure: stage.figure
        mood: stage.mood
        reach: stage.reach
    }
}
