import QtQuick
import qs.config
import qs.components
import qs.services

Item {
    id: g
    required property var win
    readonly property alias drag: drag
    property string kind: "rest"
    readonly property real give: kind === "rest" ? drag.shiftY : 0
    readonly property real pull: drag.axis === "x" ? 0 : kind === "rest" ? Math.min(0, drag.at) : drag.at
    readonly property real lift: Math.max(0, pull - drag.seated)
    readonly property string what: win.panelHere ? "panel" : win.notchMenuOpen ? "menu" : win.cardHere ? "card" : !win.grown ? "rest" : win.hoverFull ? "full" : "glance"
    readonly property bool sideways: kind === "rest" || kind === "glance" || kind === "full"
    readonly property bool opens: kind === "glance" || (kind === "card" && win.peekHere && !!Notifs.peek)
    property real inHand: drag.moved && drag.axis !== "x" && kind !== "rest" ? 1 : 0
    Behavior on inHand { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    property var behind: null
    property bool catching: false
    readonly property bool catchable: win.returning && behind !== null
    readonly property bool opening: (what === "panel" && !win.pv.settled) || (what === "menu" && !win.mv.settled)

    Pull {
        id: drag
        along: ["panel", "menu", "card"].includes(g.what) ? "y" : ""
        outY: -1
        loose: g.catchable || g.opening
        wants: g.win.notchMenuOpen || (g.win.panelHere && !Island.keyless)
        room: axis === "x" || g.kind === "rest" ? 0 : Math.max(0, g.win.sh.value - (g.win.showBar ? g.win.restH : 0))
        back: axis !== "x" && g.opens ? Theme.swipeThreshold * 2 : 0
        line: g.sideways ? Theme.swipeShort : Theme.swipeThreshold
        backLine: axis === "x" || g.kind === "rest" || g.opens ? line : Infinity
        onTaken: g.takeOver()
        onWent: (way, speed) => g.commit(way, speed)
    }
    Connections {
        target: g.win
        function onReturningChanged() { if (!g.win.returning) { g.behind = null; if (!drag.moved) drag.seated = 0; } }
    }
    Connections {
        target: drag
        function onMovedChanged() { if (!drag.moved && !g.win.returning) drag.seated = 0; }
    }

    function takeOver() {
        const seen = win.sh.value - pull, lifted = lift, caught = catchable;
        if (caught) comeBack();
        kind = what;
        if (kind === "rest" || drag.axis === "x") return;
        drag.carried -= win.sh.velocity;
        win.sh.settle();
        drag.seat(win.sh.target - seen);
        if (caught) drag.origin = 0;
        drag.seated = drag.at - lifted;
    }
    function comeBack() {
        const was = behind;
        behind = null;
        catching = true;
        if (was.kind === "panel") Island.reopen(was.island);
        else if (was.kind === "menu") Island.openNotchMenu(win.screenName);
        else { win.full = was.full; win.pushed = false; win.grown = true; }
        catching = false;
    }
    function settle(speed) {
        if (catching) return;
        if (kind === "rest" || drag.axis === "x") { drag.lose(); return; }
        const lifted = lift, off = pull;
        drag.drop();
        if (off === 0) return;
        win.sh.value = Math.max(0, win.sh.value - off);
        if (speed !== undefined) win.sh.velocity = Theme.reduceMotion ? 0 : -speed * 1000;
        drag.seated = -lifted;
    }
    function reset() {
        if (catching) return;
        settle();
        drag.seated = 0;
    }
    function commit(way, speed) {
        if (drag.axis === "x") { win.sideSwipe(drag.travel * drag.outX, speed * drag.outX * 1000); return; }
        if (kind === "rest") { win.restRow.pulled(way, drag.press); return; }
        const wheeled = drag.wheeled;
        settle(speed);
        if (way < 0) {
            if (kind === "glance") win.full = true;
            else if (Notifs.peekExpanded || speed < -Theme.swipeFlick * 2) Notifs.readInIsland(Notifs.peek);
            else Notifs.expandPeek();
            return;
        }
        if (kind === "panel") { behind = { kind: kind, island: Island.kept() }; Island.close(); }
        else if (kind === "menu") { behind = { kind: kind }; Island.closeNotchMenu(); }
        else if (kind === "card") putAway();
        else { behind = { kind: kind, full: win.full }; win.pushed = true; win.grown = false; }
        if (wheeled && kind !== "panel" && kind !== "menu") win.foldedByWheel();
    }
    function putAway() {
        win.pushed = true;
        Alerts.held = false; Notifs.peekHeld = false; Moments.cardHeld = false;
        if (win.bannerHere) Alerts.dismiss();
        else if (win.peekHere) Notifs.putAway(Notifs.peek);
        else if (win.deviceHere) Moments.dropCard();
    }
}
