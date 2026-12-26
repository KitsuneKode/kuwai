pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

Singleton {
    id: root

    property bool staged: false
    property string found: ""
    property real times: 1
    property bool failed: false
    readonly property bool on: found === "on"
    readonly property bool missing: found === "missing"
    readonly property bool busy: turner.running

    function look() {
        if (staged) return;
        if (!asker.running) asker.running = true;
        if (!sizer.running) sizer.running = true;
    }
    function turn(want) {
        if (staged || busy) return;
        failed = false;
        turner.command = [Paths.bin + "/kuwai-reader", want ? "on" : "off"];
        turner.running = true;
    }
    function magnifyToggle() {
        if (!staged) Quickshell.execDetached(["hyprctl", "eval", "kuwai.magnify(0)"]);
    }
    function magnify(want) {
        if (staged) return;
        times = Math.max(1, Math.min(10, Number(want) || 1));
        Quickshell.execDetached(["hyprctl", "eval", "kuwai.magnify(" + times + ")"]);
    }

    Process {
        id: asker
        command: ["timeout", "5", Paths.bin + "/kuwai-reader", "state"]
        stdout: StdioCollector { onStreamFinished: root.found = text.trim() || root.found }
    }
    Process {
        id: sizer
        command: ["timeout", "5", "hyprctl", "-j", "getoption", "cursor:zoom_factor"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.times = Number(JSON.parse(text).float) || 1; } catch (e) { root.times = 1; }
            }
        }
    }
    Process {
        id: turner
        onExited: code => { root.failed = code === 1; root.look(); }
    }
}
