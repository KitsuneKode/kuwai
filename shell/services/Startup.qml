pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "startup.mjs" as S

Singleton {
    id: root

    property bool staged: false
    property var items: []
    property bool ready: false
    property bool failed: false
    property string refused: ""

    function look() {
        if (staged || looker.running) return;
        failed = false;
        refused = "";
        looker.running = true;
    }
    function turn(id, on) {
        if (staged || turner.running) return;
        refused = "";
        items = S.switched(items, id, on);
        turner.asked = id;
        turner.command = [Paths.bin + "/kuwai-startup", on ? "on" : "off", id];
        turner.running = true;
    }

    Process {
        id: looker
        command: ["setpriv", "--pdeathsig", "KILL", "--", "timeout", "10", Paths.bin + "/kuwai-startup", "--json"]
        stdout: StdioCollector { id: said }
        onExited: code => {
            const found = code === 0 ? S.read(said.text) : null;
            root.failed = found === null;
            if (found) { root.items = found; root.ready = true; }
        }
    }
    Process {
        id: turner
        property string asked: ""
        onExited: code => {
            root.look();
            const item = root.items.find(i => i.id === turner.asked);
            if (code !== 0) root.refused = "Couldn't change " + (item ? item.name : "that") + ". Nothing changed.";
        }
    }
}
