import QtQuick
import Quickshell
import qs.config
import "quietHours.mjs" as Quiet

Scope {
    id: root
    required property var notifs
    property bool own: false
    property real handled: 0
    property bool stepping: false
    readonly property bool on: Settings.quietHours
    readonly property string from: Settings.quietFrom
    readonly property string until: Settings.quietUntil
    readonly property bool ready: notifs.loaded
    onOnChanged: Qt.callLater(check)
    onFromChanged: Qt.callLater(check)
    onUntilChanged: Qt.callLater(check)
    onReadyChanged: Qt.callLater(check)
    function check() {
        if (!ready) return;
        const next = Quiet.step({ dnd: notifs.dnd, own, handled }, on, new Date(), from, until);
        stepping = true;
        handled = next.handled;
        own = next.own;
        notifs.dnd = next.dnd;
        stepping = false;
        if (on) edge.interval = Math.max(1000, Math.min(15 * 60000, Quiet.untilEdge(new Date(), from, until) + 200));
    }
    Timer { id: edge; running: root.on && root.ready; repeat: true; interval: 60000; onTriggered: root.check() }
    Connections { target: root.notifs; function onDndChanged() { if (!root.stepping) root.own = false; } }
    Connections { target: Saver; enabled: root.on; function onSessionAwayChanged() { root.check(); } }
}
