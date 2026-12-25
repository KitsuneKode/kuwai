import QtQuick
import qs.config
import "../config/pull.mjs" as Rule

Item {
    id: p
    property string along: ""
    property int outX: 1
    property int outY: -1
    property real room: Infinity
    property real back: 0
    property real line: Theme.swipeThreshold
    property real backLine: Infinity
    property string locked: ""
    readonly property string axis: along || locked
    property bool held: false
    property bool wheeled: false
    property bool flying: false
    property bool loose: false
    property bool wants: false
    property bool keys: false
    onWantsChanged: if (!wants || !held) keys = wants
    onHeldChanged: if (!held && keys !== wants) { late.restart(); keys = wants; }
    readonly property bool claims: keys && !late.running
    property point press: Qt.point(0, 0)
    property real from: 0
    property real origin: 0
    property real carried: 0
    property real whole: 0
    property real was: whole
    property real seated: 0
    readonly property real lift: Math.max(0, at - seated)
    property real travel: 0
    property real flownFrom: 0
    readonly property alias at: s.value
    readonly property real shiftX: axis === "x" ? s.value * outX : 0
    readonly property real shiftY: axis === "y" ? s.value * outY : 0
    readonly property bool moved: held || !s.settled || s.value !== 0
    readonly property real gone: flying ? Math.max(0, Math.min(1, (s.value - flownFrom) / Math.max(1, s.target - flownFrom))) : 0
    signal taken()
    signal went(int way, real speed)
    signal flown()

    Spring { id: s; tier: Theme.springModerate; epsilon: 0.5; onSettledChanged: if (settled && p.flying) p.flown() }
    Fling { id: fling }

    function speed() { return axis === "x" ? fling.vx() * outX : fling.vy() * outY; }
    function lock(dx, dy) { if (dx !== 0 || dy !== 0) locked = Math.abs(dx) > Math.abs(dy) ? "x" : "y"; }
    function take(dx, dy) {
        flying = false;
        wheeled = false;
        carried = s.velocity;
        s.snap(s.value);
        if (s.value === 0) { origin = 0; locked = ""; lock(dx || 0, dy || 0); }
        held = true;
        taken();
        from = travel = Rule.travelOf(s.value, room, back);
        const v = carried / 1000;
        fling.seed(dx || 0, dy || 0, axis === "x" ? v * outX : 0, axis === "y" ? v * outY : 0);
    }
    function seat(v) {
        const d = v - s.value;
        s.snap(v);
        origin += d;
        if (held) { from += d; travel += d; }
    }
    onWholeChanged: {
        const d = whole - was;
        was = whole;
        if (held) { seat(at + d); seated += d; }
    }
    function follow(dx, dy) {
        if (!held) return;
        fling.add(dx, dy);
        if (!axis) lock(dx, dy);
        travel = from + (axis === "x" ? dx * outX : dy * outY);
        s.snap(Rule.shown(travel, room, back));
    }
    function release(v) {
        if (!held) return;
        held = false;
        const fast = v === undefined ? speed() : v;
        const way = Rule.lands(travel - origin, fast, line, backLine, Theme.swipeFlick);
        if (way) went(way, fast);
        if (!held && !flying) home(fast);
    }
    function lose() {
        if (!held) return;
        held = false;
        home(0);
    }
    function home(v) {
        if (s.value === 0) return;
        s.velocity = s.value > -back && s.value <= room ? v * 1000 : 0;
        s.target = 0;
    }
    function drop() {
        held = flying = false;
        origin = 0;
        s.snap(0);
    }
    function fly(to, v) {
        flownFrom = s.value;
        flying = true;
        s.velocity = v * 1000;
        s.target = to;
        if (s.settled) flown();
    }
    function wheel(d) {
        if (held && !wheeled) return false;
        if (!held) {
            if (d <= 0 && backLine === Infinity) return false;
            if (axis === "x") drop();
            take(0, 1);
            wheeled = true;
        }
        const next = travel - from + d;
        if (from - origin + next <= 0 && backLine === Infinity) { wheelEnd.stop(); lose(); return false; }
        follow(0, next * outY);
        wheelEnd.speed = speed();
        wheelEnd.restart();
        return true;
    }
    Timer { id: late; interval: Theme.hoverLeaveMs }
    Timer { id: wheelEnd; property real speed: 0; interval: 80; onTriggered: if (p.wheeled) p.release(speed) }
    Shortcut { sequence: "Escape"; enabled: p.held; onActivated: p.lose(); onActivatedAmbiguously: p.lose() }
}
