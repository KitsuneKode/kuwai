pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

Singleton {
    id: root
    property var data: null
    property bool failed: false
    readonly property var now: data && data.channel === "stable" ? data.now : null
    readonly property var other: now ? data.other : null
    readonly property bool newer: !!data && data.newer === true
    readonly property bool switching: switcher.running

    function when(v) { return v && v.at > 0 ? Dates.stamp(new Date(v.at)) : ""; }
    function read() { if (!reader.running) reader.running = true; }
    function change() {
        if (!other || switching) return;
        failed = false;
        switcher.running = true;
    }
    Process {
        id: reader
        command: [Paths.bin + "/kuwai", "versions"]
        stdout: StdioCollector {
            onStreamFinished: { try { root.data = JSON.parse(text); } catch (e) {} }
        }
    }
    Process {
        id: switcher
        command: ["systemd-run", "--user", "--collect", "--quiet", "--wait", "--slice=app.slice",
                  "--description=kuwai: changing version", Paths.bin + "/kuwai", "rollback"]
        onExited: code => { root.failed = code !== 0; root.read(); }
    }
}
