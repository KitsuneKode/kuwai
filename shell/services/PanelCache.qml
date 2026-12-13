pragma Singleton

import QtQuick
import Quickshell
import qs.config
import "caches.mjs" as Caches

Singleton {
    id: root
    property var store: ({})
    readonly property int ttlMs: Theme.panelForgetMs * 5
    readonly property bool away: Saver.showing || Saver.locked || Saver.screensOff
    onAwayChanged: if (away) clear()
    function get(key) { return Caches.getTimed(store, key, Date.now(), ttlMs); }
    function put(key, value) {
        store = Caches.putTimed(store, key, value, Date.now(), ttlMs);
        expire.restart();
    }
    function clear() {
        expire.stop();
        if (Object.keys(store).length > 0) store = ({});
    }
    Timer {
        id: expire
        interval: root.ttlMs
        onTriggered: {
            const next = Caches.pruneTimed(root.store, Date.now(), root.ttlMs);
            if (next !== root.store) root.store = next;
            if (Object.keys(root.store).length > 0) restart();
        }
    }
}
