pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

Singleton {
    id: root
    property var queue: []
    property string fetching: ""
    signal changed()
    function next() {
        if (fetching || !queue.length) return;
        fetching = queue.shift();
        submit({ op: "preview", id: fetching }, result => {
            fetching = "";
            if (result.off) queue = [];
            changed();
            next();
        });
    }
    function submit(job, receive) {
        const p = task.createObject(root, { job, receive });
        p.running = true;
        return p;
    }
    function save(job) {
        submit(job, result => {
            if (Saver.sessionAway || Notifs.sharing || Clipboard.recSince > 0) return;
            Moments.show({ kind: "copied", label: "Buckets", value: result.label, ring: -1,
                tone: result.error ? Theme.orange : Theme.textPrimary }, Theme.undoMs);
        });
    }
    Component {
        id: task
        Process {
            id: worker
            required property var job
            required property var receive
            command: ["setpriv", "--pdeathsig", "KILL", "--", "python3", Paths.root + "/lib/kuwai_bucket_job.py"]
            stdinEnabled: true
            onStarted: write(JSON.stringify(job) + "\n")
            stdout: StdioCollector {
                onStreamFinished: {
                    let result;
                    try { result = JSON.parse(text); }
                    catch (e) { result = { error: true, label: "Couldn’t open Buckets." }; }
                    if (result.pending?.length && worker.job.op !== "move") {
                        root.queue = [...new Set(root.queue.concat(result.pending))];
                        root.next();
                    }
                    worker.receive(result);
                    if (!result.error && (worker.job.op !== "receive" || result.ids) && ["save", "receive", "move", "history", "clipboard", "import"].includes(worker.job.op))
                        root.changed();
                }
            }
            onExited: Qt.callLater(() => worker.destroy())
        }
    }
}
