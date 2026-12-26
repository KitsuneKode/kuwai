// Swipe a row away sideways (the notch's list, the center's rows): the
// gestures rule in one place. While the pointer is down the row is the
// pointer, 1:1. Let go and a spring finishes it at the pointer's speed (Fling):
// out past 40 % of its width or on a flick outward, home otherwise; a flick
// back home keeps it. Grab it mid-flight and it stays under the pointer. The
// fade is the distance travelled, so a caught row is never left half-faded.
//
//   SwipeAway { id: swipe; span: row.width; onLeaving: …remove it… }
//   transform: Translate { x: swipe.offset }
//   opacity: swipe.fade
//
// `leaving` fires the moment it's going (release past the line, the × or
// Delete): remove the row then, so the rows below close the gap while it
// slides, not after. `away(dir)` sends it out without a drag. Still here `keepMs`
// later, it springs home and says `kept`; Escape or a lost pointer: home too.
import QtQuick
import qs.config

DragHandler {
    id: h
    property real span: 300                  // the row's width: how far "out" is
    readonly property real offset: sx.value
    readonly property real fade: Math.max(0, 1 - Math.abs(sx.value) / Math.max(1, span))
    property bool gone: false
    property bool held: false
    property int keepMs: Theme.swipeOutMs + 900
    signal leaving()
    signal kept()
    signal refused()

    readonly property Timer keep: Timer {
        interval: h.keepMs
        running: h.gone
        onTriggered: { h.gone = false; h.sx.target = 0; h.kept(); }
    }

    target: null
    yAxis.enabled: false                     // the list scrolls; only sideways is ours

    readonly property Spring sx: Spring { tier: Theme.springModerate; epsilon: 0.5 }
    readonly property Fling fling: Fling {}
    property real grab: 0

    function away(dir) {
        if (held) { refused(); return; }
        if (gone) return;
        gone = true;
        sx.velocity = 0;
        sx.target = (dir < 0 ? -1 : 1) * span;
        leaving();
    }

    // Back in place, as new (a row reused for another notification).
    function reset() { gone = false; sx.snap(0); }

    property bool following: false
    function end(kept, speed) {
        if (!following) return;
        following = false;
        if (gone) return;
        const x = sx.value, dir = x < 0 ? -1 : 1;
        const flick = kept ? speed * dir : 0;   // px/ms, + is outward
        if (kept && !held && Math.abs(x) > 2 && flick > -Theme.swipeFlick
                && (Math.abs(x) >= span * 0.4 || flick > Theme.swipeFlick)) {
            gone = true;
            sx.velocity = Math.max(0, flick) * dir * 1000;
            sx.target = dir * span;
            leaving();
            return;
        }
        sx.velocity = held ? 0 : flick * dir * 1000;
        sx.target = 0;
        if (kept && held && Math.abs(x) > 2) refused();
    }
    onActiveChanged: {
        if (!active) { Qt.callLater(end, enabled, fling.vx()); return; }
        if (gone) return;
        following = true;
        grab = sx.value;                     // caught on its way home: from here
        sx.snap(grab);
        fling.reset();
    }
    onCanceled: end(false, 0)
    onEnabledChanged: if (!enabled) end(false, 0)
    readonly property Shortcut leaveKey: Shortcut { sequence: "Escape"; context: Qt.ApplicationShortcut; enabled: h.following; onActivated: h.end(false, 0); onActivatedAmbiguously: h.end(false, 0) }
    onTranslationChanged: {
        if (gone || !following) return;
        fling.add(translation.x, 0);
        sx.snap(grab + (held ? Theme.swipeDamp(translation.x) : translation.x));
    }
}
