pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "slow.mjs" as S

Singleton {
    id: root

    property bool staged: false
    property var report: null
    property bool failed: false
    readonly property bool looking: !report && !failed

    function look() {
        if (staged || looker.running) return;
        report = null;
        failed = false;
        looker.running = true;
    }
    function leave() {
        if (staged) return;
        looker.running = false;
        report = null;
        failed = false;
    }
    function note(kind, app) {
        Quickshell.execDetached([Paths.bin + "/kuwai-slow", "--note", kind].concat(app ? [String(app)] : []));
    }

    Process {
        id: looker
        command: ["setpriv", "--pdeathsig", "KILL", "--", "timeout", "30", Paths.bin + "/kuwai-slow", "--json"]
        stdout: StdioCollector { id: said }
        onExited: {
            root.report = S.read(said.text);
            root.failed = !root.report;
        }
    }
}
