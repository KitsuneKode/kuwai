import QtQuick
import Quickshell
import Quickshell.Wayland
import "mediaHold.mjs" as Logic

Scope {
    id: hold

    property var wake: Logic.initial()
    readonly property bool holding: wake.holding
    readonly property bool up: Logic.up(wake)

    function woke() {
        wake = Logic.woke(wake, Saver.mediaKeyAt, Date.now());
        if (wake.grace) graceEnd.restart(); else graceEnd.stop();
    }
    function touched() {
        if (!wake.grace) return;
        graceEnd.stop();
        wake = Logic.touched(wake);
    }
    function release() {
        graceEnd.stop();
        wake = Logic.initial();
    }

    Timer { id: graceEnd; interval: Logic.graceMs; onTriggered: hold.wake = Logic.graceOver(hold.wake) }
    IdleMonitor {
        enabled: hold.holding
        timeout: Logic.heldIdleS
        respectInhibitors: false
        onIsIdleChanged: if (!isIdle && hold.holding) hold.woke()
    }
    Connections { target: Saver; function onMediaKey() { hold.touched(); } }
}
