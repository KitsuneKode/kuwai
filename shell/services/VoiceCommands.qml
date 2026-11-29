pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "voiceCommands.mjs" as V

Singleton {
    id: root

    property var groups: []
    property string state: ""
    readonly property bool loaded: state !== "" && state !== "loading"
    readonly property bool failed: state === "missing" || state === "stalled"
    readonly property int total: V.count(groups)
    readonly property string problem: V.problem(state)

    function load() {
        if (reader.running) return;
        if (!groups.length) state = "loading";
        reader.running = true;
    }
    function rows(query) { return V.rows(groups, query); }
    function examples(group) { return V.examples(group, 3); }

    property int exitCode: -1
    property bool streamDone: false
    function finish() {
        if (exitCode < 0 || !streamDone) return;
        const g = exitCode === 0 ? V.parse(listed.text) : [];
        if (g.length) groups = g;
        state = V.stateAfter(exitCode, groups.length);
    }

    Process {
        id: reader
        command: ["sh", "-c", "command -v shuush >/dev/null 2>&1 || exit 3; exec timeout -k 1 5 shuush do list --json"]
        onStarted: { root.exitCode = -1; root.streamDone = false; }
        stdout: StdioCollector { id: listed; onStreamFinished: { root.streamDone = true; root.finish(); } }
        onExited: code => { root.exitCode = code; root.finish(); }
    }
}
