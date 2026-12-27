pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

Singleton {
    id: root
    property string snapshot: ""
    readonly property var values: {
        const result = {};
        for (const line of snapshot.split("\n")) {
            const separator = line.indexOf("=");
            if (separator > 0) result[line.slice(0, separator)] = line.slice(separator + 1);
        }
        return result;
    }
    readonly property bool trackpadNatural: (values["ptr.trackpad-natural"] || "on") === "on"
    readonly property bool mouseNatural: (values["ptr.mouse-natural"] || "off") === "on"

    function reload() { stateFile.reload(); }

    FileView {
        id: stateFile
        path: Paths.stateHome + "/kuwai/state"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.snapshot = text()
        onLoadFailed: error => { if (error === FileViewError.FileNotFound) root.snapshot = ""; }
    }
}
