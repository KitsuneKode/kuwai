pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "agentDesktops.mjs" as Desk

Singleton {
    id: root
    property var list: []
    readonly property int count: list.length
    readonly property string countText: Desk.countText(count)
    readonly property string markText: Desk.markText(list)
    property string chosen: ""
    property bool starting: false
    property string problem: ""
    property string startable: ""
    readonly property string startableName: startable ? Desk.nameOf(startable) : ""
    property real askedAt: 0
    function refresh() { if (!reader.running) reader.running = true; }
    Process { id: reader; command: [Paths.bin + "/kuwai-desktop", "_index"] }
    function heard(text) {
        list = Desk.read(text);
        const more = Desk.extra(text);
        startable = more.startable[0] || "";
        if (!starting) return;
        if (more.failedAt * 1000 >= askedAt) problem = more.failed;
        else if (!list.some(d => d.agent === startable && d.since * 1000 >= askedAt - 1000)) return;
        starting = false;
        deadline.stop();
    }
    function startPrivate() {
        if (starting || startable === "" || Saver.sessionAway || Saver.locked || Notifs.sharing) return;
        starting = true;
        problem = "";
        askedAt = Date.now();
        Apps.run([Paths.bin + "/kuwai-desktop", "agent", startable, "--network"]);
        deadline.restart();
    }
    Timer {
        id: deadline
        interval: 60000
        onTriggered: { root.starting = false; root.problem = root.startableName + " didn’t open. Try again."; }
    }
    readonly property var shown: list.find(d => d.id === chosen) || list[0] || null
    function nameOf(d) { return d ? Desk.nameOf(d.agent) : ""; }
    function open(screen, via, from) { Island.open("desktops", screen || "", via || "pointer", from || ""); }
    FileView {
        id: index
        path: Paths.runtime + "/kuwai/agent-desktops.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.heard(text())
        onLoadFailed: { root.list = []; index.setText('{"v":1,"desktops":[]}'); }
    }
    IpcHandler {
        target: "agentdesktops"
        function view(id: string): void { root.chosen = id; root.open("", "keys"); }
        function count(): int { return root.count; }
    }
}
