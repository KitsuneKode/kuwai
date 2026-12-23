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
    function startPrivate() {
        if (starting || Saver.sessionAway || Saver.locked || Notifs.sharing) return;
        starting = true;
        problem = "";
        Apps.run([Paths.bin + "/kuwai-desktop", "agent", "opencode", "--network"]);
        deadline.restart();
    }
    onCountChanged: if (count && starting) { starting = false; deadline.stop(); }
    Timer {
        id: deadline
        interval: 30000
        onTriggered: { root.starting = false; root.problem = "Couldn’t open OpenCode. Check that the system package is installed."; }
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
        onLoaded: root.list = Desk.read(text())
        onLoadFailed: { root.list = []; index.setText('{"v":1,"desktops":[]}'); }
    }
    IpcHandler {
        target: "agentdesktops"
        function view(id: string): void { root.chosen = id; root.open("", "keys"); }
        function count(): int { return root.count; }
    }
}
