import QtQuick
import qs.config
import qs.components
import qs.services
import "../../services/companionReactions.mjs" as M
import "../../services/companionShape.mjs" as Shapes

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

    width: (Shapes.SPAN + 2 * Shapes.SWING) * unit
    height: (Shapes.TALL + Shapes.SWING) * unit + overlap
    clip: true

    readonly property bool animatingNow: stepper.running || fade.running
    property bool countedAnim: false
    property bool countedLinger: false
    function syncAnim() {
        const now = animatingNow;
        if (now === countedAnim) return;
        countedAnim = now;
        Companion.animatingStages = Math.max(0, Companion.animatingStages + (now ? 1 : -1));
    }
    function syncLinger() {
        const now = linger.running;
        if (now === countedLinger) return;
        countedLinger = now;
        Companion.lingerTimers = Math.max(0, Companion.lingerTimers + (now ? 1 : -1));
    }
    onAnimatingNowChanged: syncAnim()
    onStillChanged: {
        if (!still || (!body.out && !moving)) return;
        moving = false;
        if (!body.out) {
            fade.stop();
            linger.stop();
            M.rest(body);
            publish();
            home();
            return;
        }
        const finishing = body.act === "finish";
        if (finishing && Companion.cue && Companion.cue.reaction === "agent_milestone") {
            M.come(body, Companion.cue, { side: -1, toward: 0, still: true });
            M.rest(body);
            publish();
            opacity = 1;
            linger.restart();
            return;
        }
        M.rest(body);
        publish();
        opacity = 1;
    }
    Component.onCompleted: {
        Companion.activeStages++;
        syncAnim();
        syncLinger();
    }
    Component.onDestruction: {
        if (countedAnim) {
            countedAnim = false;
            Companion.animatingStages = Math.max(0, Companion.animatingStages - 1);
        }
        if (countedLinger) {
            countedLinger = false;
            Companion.lingerTimers = Math.max(0, Companion.lingerTimers - 1);
        }
        Companion.activeStages = Math.max(0, Companion.activeStages - 1);
    }

    function enter(cue) {
        if (!cue) return;
        fade.stop();
        linger.stop();
        const pin = Companion.staged ? Companion.staged.at : undefined;
        if (pin !== undefined) {
            body = M.posed(cue.reaction, pin, {
                side: -1, toward: host.toward, leaving: Companion.staged.leaving === true,
                level: cue.level, critical: cue.critical, still: still
            });
            publish();
            opacity = 1;
            return;
        }
        M.come(body, cue, { side: -1, toward: cue.reaction === "agent_waiting" ? host.toward : 0, still: still });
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
        linger.stop();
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
        if (M.finished(body)) Companion.finishDone();
        if (M.gone(body)) { moving = false; home(); return; }
        if (body.still) moving = false;
    }
    FrameAnimation { id: stepper; running: stage.moving && !stage.still; onTriggered: stage.tick(Math.min(frameTime, 0.05)) }
    NumberAnimation {
        id: fade
        target: stage; property: "opacity"
        easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut
        onFinished: if (to === 0) stage.home()
    }
    Timer { id: linger; interval: Theme.copiedMs; onRunningChanged: stage.syncLinger(); onTriggered: Companion.finishDone() }

    Connections {
        target: stage.host
        function onAnchorXChanged() { if (!stage.moving && !stage.still) stage.go(); }
    }

    Item {
        anchors.fill: parent
        opacity: Theme.notchFill.a
        layer.enabled: true
        layer.smooth: true
        CompanionFigure {
            x: Shapes.SWING * stage.unit
            y: stage.overlap
            unit: stage.unit
            figure: stage.figure
            mood: stage.mood
        }
    }
}
