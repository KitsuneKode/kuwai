pragma Singleton

import Quickshell
import Quickshell.Io
import qs.config

Singleton {
    id: root
    property string state: "idle"
    property int progress: 0
    signal finished()

    function start() {
        if (worker.running) return;
        progress = 0;
        state = "rendering";
        worker.running = true;
    }

    Process {
        id: worker
        command: ["setpriv", "--pdeathsig", "TERM", "--", Paths.bin + "/kuwai-wall", "koipond"]
        stdout: SplitParser {
            onRead: line => {
                try { root.progress = JSON.parse(line).progress; } catch (e) {}
            }
        }
        onExited: code => {
            root.state = code === 0 ? "idle" : "failed";
            if (code === 0) root.finished();
        }
    }
}
