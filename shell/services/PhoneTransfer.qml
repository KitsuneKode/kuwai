pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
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
    property bool approved: false
    readonly property bool accepted: busy || (approved && (stage === "allow" || stage === "ask"))
    readonly property bool idle: !worker.running && !rearm.running && !linger.running
    readonly property bool unread: stage === "done" && !!detail.text
    readonly property bool guarded: guard.running
    readonly property bool terminal: ["done", "refused", "failed", "battery", "requested", "forgot", "changed"].includes(stage)
    readonly property bool standby: job.mode === "ready" && ["loading", "listening"].includes(stage)
    readonly property bool marked: !hidden && ((running && !standby) || busy || unread || stage === "ask" || linger.running)
    readonly property real fraction: busy && detail.total ? detail.count / detail.total : 0
    readonly property string label: busy ? (stage === "sending" ? "Sending " : "Receiving ") + Math.floor(fraction * 100) + "%"
        : detail.permission === "asking" ? "Waiting" : detail.firewall ? "Blocked"
        : stage === "listening" ? "Ready · " + detail.minutes + "m"
        : stage === "done" ? detail.text ? "Text" : detail.path ? "Saved" : "Sent"
        : stage === "failed" ? "Stopped" : stage === "refused" ? "Declined"
        : stage === "ask" || stage === "allow" ? "Review" : "Phone"
    signal kept(var paths)
    onHiddenChanged: {
        tries = 0;
        if (hidden && !accepted) cancel();
        if (!hidden && stage === "done" && !unread) linger.restart();
    }
    property bool always: false
    property var pending: null
    property var receipt: null
    FileView {
        path: Paths.stateHome + "/kuwai/phone-wifi.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try { root.always = JSON.parse(text()).length > 0; }
            catch (e) { root.always = false; }
        }
        onLoadFailed: root.always = false
    }
    property int tries: 0
    readonly property string wifiName: {
        for (const device of Networking.devices.values) {
            const net = device.type === DeviceType.Wifi ? device.networks.values.find(n => n.connected) : null;
            if (net) return net.name;
        }
        return "";
    }
    onWifiNameChanged: tries = 0
    onAlwaysChanged: tries = 0
    Timer { id: guard; interval: Theme.askGuardMs }
    Timer {
        id: rearm
        interval: Theme.panelPollMs
        running: root.always && root.tries < 6 && !root.hidden && !root.running && !root.pending && !root.unread && !Island.shelfOpenOn && !linger.running
        onTriggered: root.start("ready")
    }
    function open(paths, text, mode) {
        if (hidden || mode === "resume") return;
        if (standby && running) {
            pending = { paths, text, mode };
            worker.running = false;
            return;
        }
        if (running) return;
        show(paths, text);
        if (mode) start(mode);
        else if (stage === "choose") start("list");
    }
    function show(paths, text) {
        if (running || hidden) return;
        linger.stop();
        job = { paths, text };
        detail = { state: text || paths?.length ? "choose" : "empty" };
    }
    function start(mode, target) {
        if (running || hidden || !mode) return;
        linger.stop();
        submitted = false;
        approved = false;
        receipt = mode === "remember" ? detail : null;
        if (["receive", "browser", "ready", "paste"].includes(mode)) job = {};
        job = { mode, target, paths: job.paths || [], text: job.text || "" };
        detail = { state: "loading" };
        worker.running = true;
    }
    function answer(action, value) {
        if (!running || hidden || submitted || (action === "accept" && guarded)) return;
        if (action === "always") job = Object.assign({}, job, { persist: true });
        approved = action === "accept";
        submitted = true;
        worker.write(JSON.stringify({ action, offer: detail.offer || "", name: value.trim(), ip: value.trim(), pin: value }) + "\n");
    }
    function cancel() {
        pending = null;
        receipt = null;
        linger.stop();
        detail = {};
        job = {};
        submitted = false;
        approved = false;
        worker.running = false;
    }
    function saveBucket(request) {
        if (detail.saving) return;
        const event = Object.assign({}, detail, { saving: true });
        detail = event;
        Buckets.submit(request, result => {
            const previous = event.bucket;
            if (previous?.ids && result.error)
                result = Object.assign({}, previous, { label: result.label, error: true });
            else if (previous?.moreText && request.op === "move" && result.ids)
                result = Object.assign({}, result, { moreText: true, label: result.label + " · Other lines not saved" });
            const done = Object.assign({}, event, { bucket: result, saving: false });
            if (detail === event) detail = done;
            if (receipt === event) receipt = done;
        });
    }
    function removeCopies() {
        if (hidden || detail.saving || !detail.bucket?.ids || !detail.copies?.length) return;
        const event = Object.assign({}, detail, { saving: true });
        detail = event;
        Buckets.submit({ op: "removeCopies", copies: event.copies }, result => {
            if (detail !== event) return;
            detail = Object.assign({}, event, { saving: false, copies: [], copyStatus: result.label,
                path: result.remaining || result.error ? event.path : "" });
        });
    }
    function receivedText(event) {
        detail = event;
        saveBucket({ op: "receive", text: event.text, source: event.sender || "Phone" });
    }
    function update(event) {
        if (!Shelf.phoneStep(stage, event.state)) return;
        submitted = false;
        approved = false;
        if (event.state === "ask" || event.state === "allow") guard.restart();
        if (event.state === "listening") tries = 0;
        else if (job.mode === "ready" && ["offline", "failed"].includes(event.state)) tries++;
        if (event.state === "kept") {
            detail = event;
            Island.shelfKeep(event.paths);
            kept(event.paths);
            return;
        }
        if (job.mode === "remember" && receipt) {
            const changes = event.state === "changed" ? { candidate: null, remembered: event.name, rememberError: "" }
                : { rememberError: event.reason || "name" };
            detail = Object.assign({}, receipt, changes);
            receipt = null;
            job = { mode: "receive" };
            return;
        }
        if (event.state === "selected") job = { mode: "phone", paths: event.paths };
        if (event.state === "choose" && event.paths) job = { paths: event.paths };
        if (event.state === "listening" && job.persist) always = true;
        if (event.state === "changed" && job.mode === "disable") always = false;
        if (event.state === "done" && event.text) receivedText(event);
        else detail = event;
        if (hidden && running && !accepted && !terminal) return cancel();
        if (stage === "finding") {
            if (Island.shelfOpenOn && !hidden) answer("find", "");
            else cancel();
        }
        if (terminal && !unread && (["phone", "nearby", "receive", "browser", "paste"].includes(job.mode) || (job.mode === "ready" && stage !== "failed"))) linger.restart();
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
            if (root.pending && !worker.running) {
                const next = root.pending;
                root.pending = null;
                root.show(next.paths, next.text);
                if (next.mode) root.start(next.mode);
                else if (root.stage === "choose") root.start("list");
                return;
            }
            if (!worker.running && !root.terminal && root.stage && !["options", "choose", "empty", "kept", "offline"].includes(root.stage))
                root.update({ state: "failed" });
        })
    }
}
