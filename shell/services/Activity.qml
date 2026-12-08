pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "activity.mjs" as A
import "rowFilter.mjs" as F

Singleton {
    id: root

    property int watchers: 0
    onWatchersChanged: sync()
    function watch() {
        if (watchers === 0) { waitFrom = Date.now(); refreshing = ready && waitFrom - lastAt > Theme.panelFirstPollMs; }
        watchers++;
    }
    function unwatch() {
        watchers = Math.max(0, watchers - 1);
        if (watchers > 0) return;
        armedKey = "";
        armedAction = "";
        openKey = "";
        disarm.stop();
        if (failed || !ready) clear();
    }

    property bool ready: false
    property bool refreshing: false
    property double waitFrom: 0
    property bool failed: false
    property string filter: ""
    onFailedChanged: sync()
    property double lastAt: 0
    property int crashes: 0
    property int cpus: 1
    property bool hold: false
    property string armedKey: ""
    property string armedAction: ""
    property var snap: A.empty()
    property var notes: ({})
    property var childNotes: ({})
    property string openKey: ""
    property string sortBy: "cpu"
    property string sortDir: "desc"
    readonly property string sortText: A.sortWords({ by: sortBy, dir: sortDir })
    property var shown: []
    property var last: ({})
    readonly property ListModel rows: rowModel
    readonly property int count: rowModel.count
    property int total: 0
    readonly property string countText: F.countText(rowModel.count, total, filter, "app", "apps")
    readonly property string view: A.viewState({ failed: failed, ready: ready, count: total })
    readonly property bool busy: ender.running

    ListModel { id: rowModel }

    function clear() {
        ready = false;
        refreshing = false;
        failed = false;
        hold = false;
        armedKey = "";
        armedAction = "";
        snap = A.empty();
        notes = ({});
        childNotes = ({});
        openKey = "";
        shown = [];
        last = ({});
        total = 0;
        rowModel.clear();
        disarm.stop();
    }

    function setFilter(q) {
        const next = String(q || "");
        if (next === filter) return;
        filter = next;
        if (ready) render();
    }

    function sync() { stream.running = watchers > 0 && !failed; }

    function retry() {
        waitFrom = Date.now();
        failed = false;
        ready = false;
    }

    function fail() { failed = true; }

    function setSort(next) {
        if (next.by === sortBy && next.dir === sortDir) return;
        sortBy = next.by;
        sortDir = next.dir;
        if (!ready) return;
        snap = A.resort(snap, { by: sortBy, dir: sortDir });
        render();
    }
    function pickSort(by) { setSort(A.pickSort({ by: sortBy, dir: sortDir }, by)); }
    function cycleSort() { setSort(A.cycleSort({ by: sortBy, dir: sortDir })); }

    function childrenOf(key) {
        const r = snap.rows[key];
        return r && Array.isArray(r.children) ? r.children : [];
    }

    function take(line) {
        const f = A.parseFrame(line);
        if (f) feed(f);
    }

    function show(raw) { take(JSON.stringify(raw)); }

    function feed(frame) {
        snap = A.step(snap, frame, { freeze: hold || armedKey !== "", sort: { by: sortBy, dir: sortDir } });
        cpus = snap.cpus;
        ready = true;
        refreshing = false;
        failed = false;
        lastAt = Date.now();
        crashes = 0;
        const arm = A.keepArmed({ key: armedKey, action: armedAction }, snap.keys);
        if (arm.key !== armedKey) { armedKey = arm.key; armedAction = arm.action; disarm.stop(); }
        const kept = {};
        for (const k of snap.keys) if (notes[k]) kept[k] = notes[k];
        if (Object.keys(kept).length !== Object.keys(notes).length) notes = kept;
        const pids = {};
        for (const k of snap.keys) for (const c of childrenOf(k)) pids[c.pid] = true;
        const left = {};
        for (const p in childNotes) if (pids[p]) left[p] = childNotes[p];
        if (Object.keys(left).length !== Object.keys(childNotes).length) childNotes = left;
        render();
    }

    function rowOf(key) {
        const r = snap.rows[key];
        return {
            key: key, kind: r.kind, unit: r.unit, appId: r.id, launcher: r.launcher, label: r.label, main: r.main,
            pid: r.pid, procs: r.procs, cpu: r.cpu, mem: r.mem, locked: r.protected,
            tone: A.cpuTone(r.cpu, snap.cpus), heat: A.heatWord(A.cpuTone(r.cpu, snap.cpus)), cpuText: A.cpuText(r.cpu, snap.cpus), memText: A.memText(r.mem), swapText: A.swapText(r.swap),
            detail: A.detail(r), note: notes[key] || ""
        };
    }

    function render() {
        total = snap.keys.length;
        const next = F.pick(snap.keys, snap.rows, filter, F.activityFields);
        for (const op of A.diff(shown, next)) {
            if (op.op === "remove") rowModel.remove(op.at);
            else if (op.op === "move") rowModel.move(op.from, op.to, 1);
            else rowModel.insert(op.at, rowOf(op.key));
        }
        shown = next.slice();
        const seen = {};
        for (let i = 0; i < next.length; i++) {
            const row = rowOf(next[i]);
            const text = JSON.stringify(row);
            seen[next[i]] = text;
            if (last[next[i]] !== text) rowModel.set(i, row);
        }
        last = seen;
    }

    function press(key, action, name) {
        const r = A.press({ key: armedKey, action: armedAction }, key, action);
        armedKey = r.armed.key;
        armedAction = r.armed.action;
        if (armedKey !== "") disarm.restart(); else disarm.stop();
        if (r.fire) end(key, action === "force", name);
    }

    function holdRow(key, action) {
        armedKey = key;
        armedAction = action;
        disarm.stop();
    }

    function letGo(key) {
        if (armedKey !== key) return;
        armedKey = "";
        armedAction = "";
    }

    function confirmRow(key, action, name) {
        letGo(key);
        end(key, action === "force", name);
    }

    function end(key, force, name) {
        const r = snap.rows[key];
        const command = A.endCommand(Paths.bin, r, force);
        if (!command.length || ender.running) return;
        const next = Object.assign({}, notes);
        next[key] = force ? "Quitting…" : "Stopping…";
        notes = next;
        ender.key = key;
        ender.name = name || r.label;
        ender.command = command;
        ender.running = true;
        render();
    }

    function endChild(key, pid, name) {
        const r = snap.rows[key];
        const child = childrenOf(key).find(c => c.pid === pid);
        const command = A.endChildCommand(Paths.bin, r, child);
        if (!command.length || ender.running) return;
        const next = Object.assign({}, childNotes);
        next[pid] = "Stopping…";
        childNotes = next;
        ender.key = "pid:" + pid;
        ender.name = name || (child ? child.comm : "");
        ender.command = command;
        ender.running = true;
    }

    function ended(key, name, result) {
        const text = A.outcome(result, name);
        if (key.indexOf("pid:") === 0) {
            const pid = key.slice(4);
            const left = Object.assign({}, childNotes);
            left[pid] = text || "Stopped";
            childNotes = left;
            return;
        }
        const next = Object.assign({}, notes);
        if (text) next[key] = text;
        else if (!snap.rows[key]) delete next[key];
        notes = next;
        render();
    }

    Timer { id: disarm; interval: Theme.undoMs; onTriggered: { root.armedKey = ""; root.armedAction = ""; } }

    Timer {
        interval: Theme.panelPollMs
        repeat: true
        running: root.watchers > 0 && !root.failed
        onTriggered: if (A.overdue({ ready: root.ready, refreshing: root.refreshing, lastAt: root.lastAt, waitFrom: root.waitFrom, now: Date.now(), poll: Theme.panelPollMs })) root.failed = true
    }

    Timer {
        interval: Theme.panelForgetMs
        running: root.watchers === 0 && root.ready
        onTriggered: root.clear()
    }

    Process {
        id: stream
        command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-activity"]
        stdout: SplitParser { onRead: line => root.take(line) }
        onExited: (code, status) => {
            if (root.watchers === 0 || root.failed) return;
            if (status === 0 || ++root.crashes > 3) root.failed = true;
            else root.sync();
        }
    }

    Process {
        id: ender
        property string key: ""
        property string name: ""
        stdout: StdioCollector {
            onStreamFinished: {
                let r = {};
                try { r = JSON.parse(text); } catch (e) {}
                root.ended(ender.key, ender.name, r);
            }
        }
    }
}
