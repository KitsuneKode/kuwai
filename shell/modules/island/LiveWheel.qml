import QtQuick
import qs.services
import "panelSwipe.mjs" as PanelSwipe

MouseArea {
    id: lw
    property string kind: ""
    property string screenName: ""
    property bool upright: true
    property Item except: null
    property bool volume: false
    property real sum: 0
    property string axis: ""
    acceptedButtons: Qt.NoButton
    hoverEnabled: false
    onEnabledChanged: sum = 0
    Timer { id: rest; interval: 160; onTriggered: { lw.axis = ""; lw.sum = 0; } }
    onWheel: wheel => {
        const px = wheel.pixelDelta, ad = wheel.angleDelta, phased = wheel.phase !== Qt.NoScrollPhase;
        const touch = PanelSwipe.isTouchpadWheel(wheel.device ? wheel.device.type : 0, px.y, px.x, wheel.phase, ad.y, ad.x);
        rest.restart();
        if (!touch) {
            if (volume && !Live.up && Math.abs(ad.y) >= Math.abs(ad.x)) { wheel.accepted = false; return; }
            if (except && except.visible && except.contains(except.mapFromItem(lw, wheel.x, wheel.y))) { wheel.accepted = false; return; }
            const raw = Math.abs(ad.x) > Math.abs(ad.y) ? ad.x : -ad.y;
            sum += (wheel.inverted || SessionState.mouseNatural ? -1 : 1) * raw;
            wheel.accepted = Live.up || Live.canCycle();
            if (Math.abs(sum) < 120) return;
            Live.notch(sum > 0 ? 1 : -1, kind, screenName);
            sum = 0;
            return;
        }
        if (wheel.phase === Qt.ScrollMomentum) { wheel.accepted = true; return; }
        if (wheel.phase === Qt.ScrollEnd) { axis = ""; Live.drop(); wheel.accepted = Live.up; return; }
        const left = PanelSwipe.wheelUpDelta(px.x, ad.x, wheel.inverted, SessionState.trackpadNatural, phased, true);
        const up = PanelSwipe.wheelUpDelta(px.y, ad.y, wheel.inverted, SessionState.trackpadNatural, phased, true);
        if (axis === "" && (left || up)) axis = Math.abs(left) >= Math.abs(up) ? "x" : "y";
        if (axis === "y" && !upright) { wheel.accepted = false; return; }
        const by = axis === "y" ? up : left;
        wheel.accepted = by === 0 ? Live.up : Live.scroll(by, kind, screenName);
    }
}
