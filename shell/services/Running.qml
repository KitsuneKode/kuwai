pragma Singleton

import QtQuick
import QtQml.WorkerScript
import Quickshell
import Quickshell.Io
import qs.config
import "running.mjs" as R
import "links.mjs" as Links

Singleton {
    id: root

    property int visit: 0
    property bool watched: false
    property bool staged: false
    property bool ready: false
    property bool failed: false
    property bool hold: false
    property bool systemOpen: false
    property string mode: "apps"
    property string filter: ""
    property var sort: ({ by: "", dir: "" })
    property var frame: null
    property var rows: ({})
    property var jobs: ({})
    property var shown: []
    property int beat: 0
    property int crashes: 0
    property double lastAt: 0
    property double waitFrom: 0
    readonly property int cpus: frame ? frame.cpus : 1
    readonly property int total: Object.keys(rows).filter(k => mode !== "ports" || rows[k].ports.length > 0).length
    readonly property int count: shown.filter(k => k[0] !== "#").length
    readonly property string face: R.face({ failed: failed, ready: ready, total: total })
    readonly property ListModel list: ListModel {}
    signal asks(string key, string process)

    function enter(as) {
        if (!watched) { waitFrom = Date.now(); crashes = 0; }
        mode = as;
        sort = { by: "", dir: "" };
        filter = "";
        hold = false;
        systemOpen = false;
        failed = false;
        watched = true;
        if (ready) render(true);
        return ++visit;
    }
    function leave(ticket) {
        if (ticket !== visit) return;
        watched = false;
        hold = false;
        filter = "";
        if (failed || !ready || staged) clear();
    }
    function clear() {
        ready = false;
        failed = false;
        staged = false;
        frame = null;
        rows = ({});
        entries = ({});
        shown = [];
        beat = 0;
        list.clear();
    }
    function retry() {
        failed = false;
        ready = false;
        crashes = 0;
        waitFrom = Date.now();
    }
    function fail() { failed = true; }

    function setFilter(q) {
        const next = String(q || "");
        if (next === filter) return;
        filter = next;
        render(true);
    }
    function pickSort(by) { sort = R.pickSort(sort, by); render(true); }
    function toggleSystem() { systemOpen = !systemOpen; render(false); }

    function show(raw) { staged = true; take(JSON.stringify(raw)); }
    function take(line, parsed) {
        const f = parsed === undefined ? R.parseFrame(line) : parsed;
        if (!f) return;
        const cold = !ready || beat === 1;
        const active = {};
        for (const k in f.rows) {
            const row = f.rows[k];
            row.label = named(row);
            if (entries[row.id] !== undefined) active[row.id] = entries[row.id];
        }
        entries = active;
        frame = f;
        ready = true;
        failed = false;
        crashes = 0;
        lastAt = Date.now();
        beat++;
        render(!hold && (cold || beat % R.BEAT === 0));
    }
    property var entries: ({})
    function named(r) {
        if (r.section !== "app" || r.id.indexOf(".") < 0) return r.label;
        if (entries[r.id] === undefined) {
            const e = DesktopEntries.heuristicLookup(r.id);
            entries[r.id] = e && e.name ? e.name : "";
        }
        return R.appName(r.label, entries[r.id]);
    }

    function render(settle) {
        if (!frame) return;
        const now = Object.assign({}, frame.rows);
        for (const k in jobs) if (!now[k] && rows[k]) now[k] = rows[k];
        rows = now;
        const next = R.arrange(now, { mode: mode, query: filter, sort: sort, cpus: frame.cpus, ram: frame.ram, system: systemOpen, before: shown, held: !settle });
        for (const op of R.diff(shown, next)) {
            if (op.op === "remove") list.remove(op.at);
            else if (op.op === "move") list.move(op.from, op.at, 1);
            else list.insert(op.at, { key: op.key });
        }
        shown = next;
    }

    function jobOf(key, process) { return jobs[process ? key + "|" + process : key] || null; }
    function keep(id, job) {
        const next = Object.assign({}, jobs);
        if (job) next[id] = job;
        else delete next[id];
        jobs = next;
    }

    function ask(key, process) {
        const r = rows[key];
        if (!r || r.guard === "no" || R.jobBusy(jobOf(key, process))) return;
        if (r.guard === "ask") asks(key, process || "");
        else stop(key, process, false, false);
    }
    function stop(key, process, confirmed, force) {
        const r = rows[key], id = process ? key + "|" + process : key;
        if (!r || R.jobBusy(jobs[id])) return;
        const kid = process ? r.children.find(c => c.pid + ":" + c.start === process) : null;
        keep(id, R.job(key, kid ? kid.comm : R.title(r), process || "", !!force, Date.now()));
        if (staged) return;
        const p = stopper.createObject(root, { job: id, command: R.stopCommand(Paths.bin, key, { process: process, confirmed: confirmed, force: force }) });
        p.running = true;
    }
    function force(key, process) {
        const id = process ? key + "|" + process : key;
        for (const p of root.stoppers) if (p.job === id && p.running) { p.write("force\n"); return; }
        stop(key, process, true, true);
    }
    property var stoppers: []

    function told(id, step) {
        const was = jobs[id];
        if (!was) return id;
        const now = R.advance(was, step, Date.now());
        const to = now.phase === "back" && !now.process ? now.key : id;
        if (to !== id) keep(id, null);
        keep(to, now);
        if (now.phase === "refused" && now.why === "ask") { keep(to, null); asks(now.key, now.process); }
        render(false);
        return to;
    }
    function expire(now) {
        const old = Object.keys(jobs).filter(k => jobs[k].until > 0 && jobs[k].until <= now);
        if (!old.length) return;
        const next = Object.assign({}, jobs);
        for (const k of old) delete next[k];
        jobs = next;
        render(false);
    }

    function openPort(port) {
        const url = "http://" + R.address(port);
        if (Links.safeLink(url)) Apps.open(url);
    }
    function copyPort(port) {
        const said = R.address(port);
        Quickshell.execDetached(["wl-copy", "--", said]);
        Moments.show({ kind: "copied", glyph: "copy", label: "Copied", value: said, ring: -1, tone: Theme.textPrimary }, Theme.copiedMs);
    }

    TickListener {
        every: "second"
        running: Object.keys(root.jobs).some(k => root.jobs[k].until > 0) && !root.staged
        onTriggered: root.expire(Date.now())
    }
    TickListener {
        every: "fiveSeconds"
        running: root.watched && !root.failed && !root.staged
        onTriggered: if (R.overdue({ ready: root.ready, lastAt: root.lastAt, waitFrom: root.waitFrom, now: Date.now(), poll: Theme.panelPollMs })) root.failed = true
    }
    Timer {
        interval: Theme.panelForgetMs
        running: !root.watched && root.ready
        onTriggered: root.clear()
    }

    readonly property bool listening: watched && !failed && !staged && !Saver.sessionAway
    property string lastLine: ""
    property string pendingLine: ""
    property string parsing: ""
    property var worker: null
    onListeningChanged: {
        if (listening) { waitFrom = Date.now(); return; }
        lastLine = pendingLine = parsing = "";
        if (worker) { worker.destroy(); worker = null; }
    }
    function receive(line) {
        if (!listening || !line) return;
        if (parsing) { pendingLine = line; return; }
        if (line === lastLine) {
            lastAt = Date.now();
            crashes = 0;
            if (++beat % R.BEAT === 0 && !hold) render(true);
            return;
        }
        if (line.length < 32768) {
            const f = R.parseFrame(line);
            if (f) { lastLine = line; take(line, f); }
            return;
        }
        if (!worker) worker = decoder.createObject(root);
        parsing = line;
        worker.sendMessage(line);
    }
    Component {
        id: decoder
        WorkerScript {
            id: parser
            source: "file://" + Quickshell.shellDir + "/services/activityWorker.mjs"
            onMessage: result => {
                if (root.worker !== parser || !root.listening) return;
                const line = root.parsing, next = root.pendingLine;
                root.parsing = root.pendingLine = "";
                if (result.frame) { root.lastLine = line; root.take(line, result.frame); }
                if (next) root.receive(next);
            }
        }
    }
    StreamWatch {
        id: stream
        description: "app activity"
        wanted: root.listening
        firstDelay: Theme.panelFirstPollMs
        command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-activity"]
        stdout: SplitParser { onRead: line => root.receive(line) }
        onDisconnected: if (root.listening && ++root.crashes > 3) root.failed = true
    }

    Component {
        id: stopper
        Process {
            id: one
            property string job: ""
            stdinEnabled: true
            stdout: SplitParser {
                onRead: line => {
                    let step = null;
                    try { step = JSON.parse(line); } catch (e) { return; }
                    one.job = root.told(one.job, step);
                }
            }
            Component.onCompleted: root.stoppers = root.stoppers.concat([one])
            onExited: {
                root.told(one.job, { s: "broken" });
                root.stoppers = root.stoppers.filter(p => p !== one);
                one.destroy();
            }
        }
    }
}
