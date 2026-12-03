pragma Singleton

import Quickshell
import Quickshell.Io
import qs.config

Singleton {
    id: root
    property string state: "idle"
    property int progress: 0
    property string message: ""
    signal finished()

    function start() {
        if (worker.running) return;
        progress = 0;
        message = "";
        state = "rendering";
        worker.running = true;
    }

    Process {
        id: worker
        command: ["setpriv", "--pdeathsig", "TERM", "--", Paths.bin + "/kuwai-wall", "koipond", "--profile", "balanced"]
        stdout: SplitParser {
            onRead: line => {
                let update = {};
                try { update = JSON.parse(line); } catch (e) {}
                if (typeof update.progress === "number") root.progress = update.progress;
                if (typeof update.error === "string") root.message = update.error;
            }
        }
        onExited: code => {
            root.state = code === 0 ? "idle" : "failed";
            if (code === 0) root.finished();
        }
    }
}
