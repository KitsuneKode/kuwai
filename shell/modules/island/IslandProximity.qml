import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/proximity.js" as Proximity
import "state.mjs" as IslandState

Item {
    id: proximity
    required property var win
    readonly property alias nearHover: nearHover
    readonly property alias nearOff: nearOff
    readonly property alias nearStrip: nearStrip
    property bool near: false
    Item {
        id: nearStrip
        visible: proximity.proximityAvailable && (win.restMode === "minimal" || win.tucked)
        width: Math.max(proximity.zoneW + 160, 360); height: 4
        x: Math.round((win.width - width) / 2); y: 0
        HoverHandler { id: nearHover; enabled: nearStrip.visible; onHoveredChanged: { proximity.dwellRetries = 0; if (hovered) { Pointer.sampleNow(); nearOff.stop(); nearDwell.restart(); } else { nearDwell.stop(); if (proximity.near) proximity.fold(450); } } }
    }
    property int dwellRetries: 0
    Timer {
        id: nearDwell
        interval: 90
        onTriggered: {
            if (!nearHover.hovered || !proximity.proximityAvailable || win.returning || win.pushed) { proximity.dwellRetries = 0; return; }
            if (Proximity.edgeSettled(Pointer, Date.now())) { proximity.near = true; proximity.dwellRetries = 0; return; }
            proximity.dwellRetries++;
            if (proximity.dwellRetries < IslandState.MAX_DWELL_RETRIES) restart();
        }
    }
    Timer { id: nearOff; interval: 450; onTriggered: if (!win.hovered && !nearHover.hovered && !proximity.inZone(20) && !proximity.onCapsule) proximity.near = false }
    function fold(ms) { nearOff.interval = ms; nearOff.restart(); }
    readonly property bool proximityAvailable: win.showBar && !win.screenFullscreen && !Saver.showing && !Saver.locked && !Saver.screensOff
    readonly property bool wantsProximity: proximityAvailable && Settings.islandProximity && ((typeof win.restMode !== "undefined" ? win.restMode : Settings.islandRest) === "minimal" || win.tucked || ((typeof win.restMode !== "undefined" ? win.restMode : Settings.islandRest) === "auto" && win.restRow.compact) || near) && !win.hovered
    property bool proximitySubscribed: false
    property bool pointerReady: false
    function syncPointerRequest() {
        if (!pointerReady) return;
        if (wantsProximity === proximitySubscribed) return;
        proximitySubscribed = wantsProximity;
        if (proximitySubscribed) Pointer.want(); else Pointer.unwant();
    }
    onWantsProximityChanged: { zoneHits = 0; syncPointerRequest(); }
    onProximityAvailableChanged: if (!proximityAvailable) near = false
    QtObject {
        Component.onCompleted: { proximity.pointerReady = true; proximity.syncPointerRequest(); }
        Component.onDestruction: { proximity.pointerReady = false; if (proximity.proximitySubscribed) { proximity.proximitySubscribed = false; Pointer.unwant(); } }
    }
    readonly property var monGeo: win.monitor && win.monitor.lastIpcObject ? win.monitor.lastIpcObject : ({})
    readonly property real localX: Pointer.x - (monGeo.x || 0)
    readonly property real localY: Pointer.y - (monGeo.y || 0)
    readonly property bool onThisScreen: localX >= 0 && localX < win.screen.width && localY >= 0 && localY < win.screen.height
    property real zoneW: win.restW
    function keepZone() { if (!near && !win.hovered) zoneW = win.restW; }
    onNearChanged: keepZone()
    function inZone(slack) {
        return onThisScreen && Proximity.inZone(localX - win.screen.width / 2, localY, zoneW, win.restH + win.top, slack);
    }
    readonly property real splitX: localX - (win.screen.width - win.width) / 2
    readonly property bool onCapsule: onThisScreen && (win.split.hitAt(splitX, localY, 10) || win.split.cardAt(splitX, localY) || (win.split.laneAt(splitX, 10) && inZone(20)))
    property int zoneHits: 0
    property bool nearHeld: false
    function holdNear() { nearDwell.stop(); nearOff.stop(); near = false; zoneHits = 0; nearHeld = true; }
    Connections { target: Notifs; function onCenterOpenChanged() { if (!Notifs.centerOpen) proximity.holdNear(); } }
    Connections {
        target: Pointer
        function onTChanged() {
            if (!proximity.wantsProximity || win.returning) { proximity.zoneHits = 0; return; }
            if (proximity.nearHeld) {
                if (proximity.inZone(20) || win.hovered) return;
                proximity.nearHeld = false;
            }
            if (proximity.onCapsule) { proximity.zoneHits = 0; if (proximity.near) nearOff.stop(); return; }
            if (proximity.inZone(proximity.near ? 20 : 0) && (proximity.near || Proximity.reaching(Pointer))) {
                proximity.zoneHits++;
                if (proximity.near) nearOff.stop();
                else if (proximity.zoneHits >= 2) { nearOff.stop(); proximity.near = true; }
            } else {
                proximity.zoneHits = 0;
                if (proximity.near && !win.hovered && !nearHover.hovered && !nearOff.running) proximity.fold(Proximity.foldDelay(Pointer));
            }
        }
    }
}
