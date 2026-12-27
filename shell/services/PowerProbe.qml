pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "powerProbe.mjs" as PP

Singleton {
    id: root

    property int watchers: 0
    onWatchersChanged: sync()
    function watch() { watchers++; }
    function unwatch() {
        watchers = Math.max(0, watchers - 1);
        if (watchers === 0 && !staged) forget();
    }

    property bool staged: false
    onStagedChanged: sync()
    property bool failed: false
    onFailedChanged: sync()
    property int crashes: 0
    property var frame: null
    readonly property bool ready: frame !== null

    function forget() {
        frame = null;
        failed = false;
        crashes = 0;
    }

    readonly property bool away: Saver.sessionAway
    onAwayChanged: sync()
    function sync() {
        const wanted = watchers > 0 && !staged && !failed && !root.away;
        if (!wanted) restart.stop();
        stream.running = wanted && !restart.running;
    }

    function retry() {
        crashes = 0;
        failed = false;
        sync();
    }

    function take(line) {
        const f = PP.parse(line);
        if (!f) return;
        frame = f;
        failed = false;
        crashes = 0;
    }

    function show(raw) {
        staged = true;
        stream.running = false;
        take(JSON.stringify(raw));
    }

    function clear() {
        staged = false;
        forget();
        sync();
    }

    Process {
        id: stream
        command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-power-probe", "--stream"]
        stdout: SplitParser { onRead: line => root.take(line) }
        onExited: (code, status) => {
            if (root.watchers === 0 || root.staged || root.failed || root.away) return;
            if (++root.crashes > 3) root.failed = true;
            else restart.restart();
        }
    }

    Timer {
        id: restart
        interval: Theme.panelFirstPollMs * Math.pow(2, Math.max(0, root.crashes - 1))
        onTriggered: root.sync()
    }
}
