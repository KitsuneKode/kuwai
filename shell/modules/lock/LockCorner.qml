// The lock and login screens' status, loose in the top-right corner as on a
// Mac's lock screen: Bluetooth when it's on, Wi-Fi or a cable, the charge
// and the battery (IslandStatus, the island's own). It arrives from the
// right a beat after the screen does; `shown` (0–1) drives it.
//
// Plugging in is a moment, as on an iPhone: the fill and the number in it count
// from empty to the charge (green while charging), and a ring pings out of
// it twice.
import QtQuick
import QtQuick.Effects
import qs.config
import qs.services
import qs.modules.island
import "../../services/lockPlate.mjs" as Plate

Item {
    id: corner
    property real shown: 1
    property real wallTone: 0
    property real scrim: 0
    property real plate: Plate.plateFor(wallTone, {
        scrim: scrim, frost: 0, tone: Theme.glassBlack.r, most: Theme.glassIsland.a,
        inks: [{ alpha: status.tint.a, want: Theme.lockSmallWant }, { alpha: status.tint.a * 0.6, want: 3 }]
    })
    Behavior on plate { enabled: corner.visible; NumberAnimation { duration: Theme.artMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut } }
    anchors { top: parent.top; right: parent.right; topMargin: 18; rightMargin: 26 }
    width: status.implicitWidth; height: status.implicitHeight
    opacity: shown
    transform: Translate { x: (1 - corner.shown) * 16 * (Theme.reduceMotion ? 0 : 1) }

    onVisibleChanged: if (!visible && sweep.running) { sweep.stop(); status.shownPct = -1; }

    Rectangle {
        anchors { fill: status; leftMargin: -Theme.s3; rightMargin: -Theme.s3; topMargin: -Theme.s2; bottomMargin: -Theme.s2 }
        visible: corner.plate > 0.005
        radius: height / 2
        color: Theme.plate(corner.plate)
    }
    IslandStatus {
        id: status
        tint: Qt.rgba(1, 1, 1, 0.92)
        bluetoothWhenOn: true
        overPicture: true
        // The picture behind is anything; a soft shadow keeps white legible.
        layer.enabled: corner.visible && corner.shown > 0.01 && !Saver.screensOff
        layer.smooth: true
        layer.effect: MultiEffect { shadowEnabled: true; shadowBlur: 0.5; shadowOpacity: 0.45; shadowVerticalOffset: 1; shadowHorizontalOffset: 0 }
        onOnACChanged: if (onAC && corner.visible && !Saver.screensOff) corner.plugged()
    }

    function plugged() {
        if (!status.hasBattery || Theme.reduceMotion) return;
        sweep.restart();
    }
    SequentialAnimation {
        id: sweep
        NumberAnimation { target: status; property: "shownPct"; from: 0; to: status.pct; duration: Theme.chargeFillMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        PauseAnimation { duration: Theme.chargeHoldMs }
        PropertyAction { target: status; property: "shownPct"; value: -1 }
    }
    Repeater {
        model: 2
        Rectangle {
            id: ping
            required property int index
            readonly property Item bat: status.batteryItem
            x: bat.x - 3; y: bat.y - 3
            width: bat.width + 6; height: bat.height + 6
            radius: height / 2
            color: "transparent"
            border.width: 1.5
            border.color: Battery.tone
            opacity: 0
            SequentialAnimation {
                running: sweep.running
                PauseAnimation { duration: Theme.chargeRingDelayMs + ping.index * Theme.chargeRingGapMs }
                ParallelAnimation {
                    NumberAnimation { target: ping; property: "scale"; from: 1; to: 1.9; duration: Theme.breatheMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                    NumberAnimation { target: ping; property: "opacity"; from: 0.9; to: 0; duration: Theme.breatheMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                }
            }
        }
    }
}
