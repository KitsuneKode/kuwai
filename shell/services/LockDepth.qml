pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "../modules/lock/lockDepth.mjs" as Depth

Singleton {
    id: root
    property var known: ({})
    property var waiting: []
    property string running: ""
    readonly property bool wanted: Settings.lockFace === "behind"
    readonly property var walls: {
        if (!wanted) return [];
        const out = [];
        for (const s of Quickshell.screens) {
            const p = Hyde.lockWallpaperFile || Hyde.wallpaperFor(s.name);
            if (p && out.indexOf(p) < 0) out.push(p);
        }
        return out;
    }
    onWallsChanged: Qt.callLater(ask, walls)
    function of(path) { return known[path] || null; }
    function ask(paths) {
        for (const p of paths) if (p && !known[p] && running !== p && waiting.indexOf(p) < 0) waiting = waiting.concat([p]);
        next();
    }
    function next() {
        if (work.running || !waiting.length) return;
        running = waiting[0];
        waiting = waiting.slice(1);
        work.command = ["nice", "-n", "10", Paths.bin + "/kuwai-lock-depth", running];
        work.running = true;
    }
    function keep(path, text) { known = Object.assign({}, known, { [path]: Depth.parse(text) }); }
    Process {
        id: work
        stdout: StdioCollector { id: said }
        onExited: {
            root.keep(root.running, said.text);
            root.running = "";
            Qt.callLater(root.next);
        }
    }
}
