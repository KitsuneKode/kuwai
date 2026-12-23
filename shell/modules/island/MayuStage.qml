import QtQuick
import qs.config
import qs.components
import qs.services
import "../../components/mayu.mjs" as M
import "../../components/mayuShape.mjs" as Shapes

Item {
    id: stage
    required property var perch
    signal left()
    readonly property real unit: perch.unit
    readonly property bool still: Theme.reduceMotion
    readonly property bool strip: perch.place === "strip"
    readonly property var body: M.create(strip ? M.STRIP_THREAD : M.THREAD)
    property var figure: M.figureOf(body)
    property string tone: "ink"
    property real sway: 0
    property real swing: 0
    property real drop: M.hidden()
    property real burst: -1
    property bool moving: false
    property int frames: 0
    property real wasX: 0
    property real wasV: 0

    x: Math.round(perch.anchorX) - width / 2
    y: perch.lip
    width: Math.ceil(Shapes.SPAN * 1.7 * unit)
    height: strip ? perch.floor : Math.ceil((M.THREAD + Shapes.TALL) * 1.35 * unit)
    clip: true
    opacity: 1

    function enter(cue) {
        if (!cue) return;
        body.lively = Mayu.level === "lively" && !still;
        fade.stop();
        const near = Date.now() - Pointer.t < 600 ? Pointer.vx / 160 : 0;
        M.come(body, cue.pose, still ? "" : cue.act, Math.abs(near) > 1 ? near : Mayu.seq % 2 ? 2.4 : -2.4);
        if (!still) { go(); return; }
        M.rest(body);
        publish();
        fade.to = 1;
        fade.from = opacity < 1 ? opacity : 0;
        fade.duration = Theme.enterMs;
        fade.start();
        if (!cue.hold && cue.act === "finish") linger.restart();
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
        if (!moving) { wasX = perch.anchorX; wasV = 0; }
        moving = true;
    }
    function publish() {
        const f = M.figureOf(body);
        const s = M.swayOf(body);
        if (!M.alike(f, figure) || Math.abs(s - sway) > 0.4 || body.still) { figure = f; sway = s; }
        tone = body.tone;
        swing = body.angle;
        drop = body.len.x;
        burst = M.struckFor(body) < 0.5 ? M.struckFor(body) : -1;
    }
    function tick(dt) {
        if (!(dt > 0)) return;
        const v = (perch.anchorX - wasX) / dt, push = (v - wasV) / dt / (30 / M.UNIT * unit);
        wasX = perch.anchorX;
        wasV = v;
        body.level = DictationLive.commanding ? Math.min(1, DictationLive.level.glow || 0) : 0;
        M.step(body, dt, { push: push });
        frames++;
        publish();
        if (M.finished(body)) Mayu.drop();
        if (M.gone(body)) { moving = false; left(); return; }
        if (body.still) moving = false;
    }
    FrameAnimation { running: stage.moving && !stage.still; onTriggered: stage.tick(Math.min(frameTime, 0.05)) }
    NumberAnimation {
        id: fade
        target: stage; property: "opacity"
        easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut
        onFinished: if (to === 0) stage.left()
    }
    Timer { id: linger; interval: Theme.copiedMs; onTriggered: Mayu.drop() }

    Connections {
        target: perch
        function onAnchorXChanged() { if (!stage.moving && !stage.still) stage.go(); }
    }
    Component.onCompleted: if (!still) Pointer.want()
    Component.onDestruction: if (!still) Pointer.unwant()
    Connections {
        target: stage.still ? null : Pointer
        function onTChanged() {
            const w = perch.win, dx = Pointer.x - w.modelData.x - (w.screenW - w.width) / 2 - perch.anchorX;
            const dy = Pointer.y - w.modelData.y - perch.lip - stage.height / 2;
            const near = Math.hypot(dx, dy);
            M.glance(stage.body, near < 420 ? dx / 160 : 0, near < 420 ? -dy / 220 : 0);
            if (near < 90) M.gust(stage.body, Pointer.vx / 260 * (1 - near / 90));
            if (!stage.body.still) stage.go();
        }
    }

    Item {
        x: stage.width / 2
        rotation: -stage.swing * 180 / Math.PI
        Rectangle {
            x: -width / 2
            y: -Theme.s2
            width: Math.max(3 / Theme.pixelRatio(stage), 4.4 * stage.unit)
            height: Math.max(0, stage.drop * stage.unit + Theme.s2)
            color: Theme.cutout
        }
        Rectangle {
            x: -width / 2
            y: -Theme.s2
            width: Math.max(1 / Theme.pixelRatio(stage), 2 * stage.unit)
            height: Math.max(0, stage.drop * stage.unit + Theme.s2)
            color: Theme.ink(1)
        }
        Mayu {
            x: -width / 2
            y: stage.drop * stage.unit
            unit: stage.unit
            figure: stage.figure
            sway: stage.sway
            tone: stage.tone
            burst: stage.burst
        }
    }
    readonly property var lipLight: M.lipLight(burst)
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width * stage.lipLight.reach
        height: 2 / Theme.pixelRatio(stage)
        opacity: stage.lipLight.alpha
        visible: opacity > 0
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Qt.alpha(Theme.positive, 0) }
            GradientStop { position: 0.5; color: Theme.positive }
            GradientStop { position: 1; color: Qt.alpha(Theme.positive, 0) }
        }
    }
}
