import QtQuick
import qs.config

DragHandler {
    id: h
    required property Pull pull
    target: null
    xAxis.enabled: pull.along !== "y"
    yAxis.enabled: pull.along !== "x"
    dragThreshold: Theme.s1
    grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromHandlersOfDifferentType
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchScreen | PointerDevice.TouchPad
    function dx() { return centroid.scenePosition.x - centroid.scenePressPosition.x; }
    function dy() { return centroid.scenePosition.y - centroid.scenePressPosition.y; }
    property bool holding: false
    readonly property bool shown: enabled && parent !== null && parent.visible
    function end(kept) {
        if (!holding) return;
        holding = false;
        if (!pull) return;
        if (kept) pull.release(); else pull.lose();
    }
    onActiveChanged: {
        if (!active) { Qt.callLater(end, false); return; }
        holding = true;
        pull.press = centroid.scenePressPosition;
        pull.take(dx(), dy());
        pull.follow(dx(), dy());
    }
    onShownChanged: if (!shown && holding) end(false)
    Component.onDestruction: if (holding && pull) pull.lose()
    onCentroidChanged: if (active && holding) pull.follow(dx(), dy())
    onGrabChanged: (change, point) => { if (change === PointerDevice.UngrabExclusive) end(point.state === EventPoint.Released); }
    onCanceled: end(false)
}
