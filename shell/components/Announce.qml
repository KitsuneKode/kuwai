pragma Singleton

import QtQuick
import Quickshell
import "../services/announce.mjs" as Logic

Singleton {
    id: root
    property var hosts: []
    property var state: Logic.fresh()
    property var log: []
    property bool locked: false
    onLockedChanged: state = Logic.drop(state)

    function attach(item) { if (item && hosts.indexOf(item) < 0) hosts = [...hosts, item]; }
    function detach(item) { hosts = hosts.filter(h => h && h !== item); }
    function host() { return hosts.find(h => h && h.visible && h.Window.active) || hosts.find(h => h && h.visible) || hosts[0] || null; }

    function say(text, how) {
        const ask = Object.assign({}, how, { text: text });
        if (!Logic.allowed(ask, locked)) return;
        state = Logic.push(state, Date.now(), ask);
        arm();
    }
    function forget(prefix) { state = Logic.drop(state, prefix); }
    function arm() {
        const ms = Logic.due(state, Date.now());
        if (ms < 0) { clock.stop(); return; }
        clock.interval = ms;
        clock.restart();
    }
    Timer {
        id: clock
        onTriggered: {
            const got = Logic.take(root.state, Date.now()), to = root.host();
            root.state = got.state;
            if (got.text) {
                root.log = [...root.log.slice(-39), got.text];
                if (to) to.Accessible.announce(got.text);
            }
            root.arm();
        }
    }
}
