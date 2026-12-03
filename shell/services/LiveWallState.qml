pragma Singleton

import Quickshell
import Quickshell.Io
import qs.config

Singleton {
    id: root
    property string globalPath: ""
    property var outputs: ({})
    property bool ready: false
    property bool viaMpv: false
    signal refreshClips()

    function forOutput(output) {
        return Object.prototype.hasOwnProperty.call(outputs, output)
            ? outputs[output] : { mode: "video", path: globalPath };
    }

    Process {
        running: true
        command: [Paths.bin + "/kuwai-livewall", "prepare"]
        onExited: code => { root.viaMpv = code === 0; root.ready = true; }
    }
    FileView {
        path: root.ready ? Paths.stateHome + "/live-wallpaper/last" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { root.globalPath = text().trim(); root.refreshClips(); }
        onLoadFailed: root.globalPath = ""
    }
    FileView {
        path: root.ready ? Paths.stateHome + "/live-wallpaper/outputs.json" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try { root.outputs = JSON.parse(text()) || ({}); } catch (e) {}
            root.refreshClips();
        }
        onLoadFailed: root.outputs = ({})
    }
}
