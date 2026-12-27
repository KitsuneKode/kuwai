pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "dropShelf.mjs" as Shelf

Singleton {
    id: root
    property var job: ({})
    property var detail: ({})
    property bool submitted: false
    readonly property string stage: detail.state || ""
    readonly property bool running: worker.running
    readonly property bool hidden: Saver.sessionAway || Notifs.sharing || Clipboard.recSince > 0
    readonly property bool busy: stage === "sending" || stage === "receiving"
    readonly property bool accepted: busy || (submitted && (stage === "allow" || stage === "ask"))
    readonly property bool terminal: ["done", "refused", "failed", "battery", "requested", "forgot", "changed"].includes(stage)
    readonly property bool marked: !hidden && (running || busy || linger.running)
    readonly property real fraction: busy && detail.total ? detail.count / detail.total : 0
    readonly property string label: busy ? (stage === "sending" ? "Sending " : "Receiving ") + Math.floor(fraction * 100) + "%"
        : stage === "done" ? detail.path ? "Saved" : "Sent"
        : stage === "failed" ? "Stopped" : stage === "refused" ? "Declined"
        : stage === "ask" || stage === "allow" ? "Review" : "Phone"
    signal kept(var paths)
    onHiddenChanged: if (hidden && !accepted) cancel()
    function show(paths, text) {
        if (running || hidden) return;
        linger.stop();
        job = { paths, text };
        detail = { state: text || paths?.length ? "choose" : "empty" };
    }
    function start(mode) {
        if (running || hidden || !mode) return;
        linger.stop();
        submitted = false;
        job = { mode, paths: job.paths || [], text: job.text || "" };
        detail = { state: "loading" };
        worker.running = true;
    }
    function answer(action, value) {
        if (!running || hidden || submitted) return;
        submitted = true;
        worker.write(JSON.stringify({ action, ip: value.trim(), pin: value }) + "\n");
    }
    function cancel() {
        linger.stop();
        detail = {};
        job = {};
        submitted = false;
        worker.running = false;
    }
    function update(event) {
        if (!Shelf.phoneStep(stage, event.state)) return;
        submitted = false;
        if (event.state === "kept") {
            detail = event;
            Island.shelfKeep(event.paths);
            kept(event.paths);
            return;
        }
        if (event.state === "choose") job = { paths: event.paths };
        detail = event;
        if (terminal && ["phone", "nearby", "receive"].includes(job.mode)) linger.restart();
    }
    Timer { id: linger; interval: Theme.undoMs * 2 }
    Process {
        id: worker
        command: ["setpriv", "--pdeathsig", "KILL", "--", "python3", Island.shelfHelper, "phone"]
        stdinEnabled: true
        onStarted: write(JSON.stringify(root.job) + "\n")
        stdout: SplitParser {
            onRead: line => {
                try { root.update(JSON.parse(line)); }
                catch (e) { root.update({ state: "failed" }); }
            }
        }
        onExited: Qt.callLater(() => {
            if (!worker.running && !root.terminal && root.stage && !["options", "choose", "empty", "kept"].includes(root.stage))
                root.update({ state: "failed" });
        })
    }
}
