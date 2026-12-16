pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "ports.mjs" as P
import "links.mjs" as Links
import "rowFilter.mjs" as F

Singleton {
    id: root

    property int watchers: 0
    property bool ready: false
    property bool refreshing: false
    property bool failed: false
    property string filter: ""
    property bool staged: false
    property bool hold: false
    property int polls: 0
    property string sortKey: "port"
    property int sortDir: 1
    property string armedKey: ""
    property string armedAction: ""
    property var snap: P.empty()
    property var latestRows: []
    property var notes: ({})
    property var shown: []
    property var last: ({})
    readonly property ListModel rows: rowModel
    readonly property int count: rowModel.count
    property int total: 0
    readonly property string countText: F.countText(rowModel.count, total, filter, "port", "ports")
    readonly property string phase: P.phase({ failed: failed, ready: ready, count: total })
    readonly property bool busy: ender.running

    ListModel { id: rowModel }

    function watch() {
        if (watchers === 0) refreshing = ready && !staged;
        watchers++;
    }
    function unwatch() {
        watchers = Math.max(0, watchers - 1);
        if (watchers > 0) return;
        armedKey = "";
        armedAction = "";
        disarm.stop();
        if (failed || !ready || staged) clear();
    }

    function setFilter(q) {
        const next = String(q || "");
        if (next === filter) return;
        filter = next;
        if (ready) render();
    }

    function clear() {
        ready = false;
        refreshing = false;
        failed = false;
        staged = false;
        hold = false;
        polls = 0;
        armedKey = "";
        armedAction = "";
        snap = P.empty();
        latestRows = [];
        notes = ({});
        shown = [];
        last = ({});
        total = 0;
        rowModel.clear();
        disarm.stop();
    }

    function retry() {
        failed = false;
        ready = false;
        staged = false;
        if (!poll.running) poll.running = true;
    }

    function chooseSort(key) {
        if (sortKey === key) sortDir = -sortDir;
        else { sortKey = key; sortDir = 1; }
        snap = P.resort(snap);
        feedRows(latestRows);
    }

    function feedText(out) {
        const rows = P.parseRows(out);
        if (rows === null) failed = true;
        else feedRows(rows);
    }

    function show(raw) { staged = true; feedText(JSON.stringify(raw)); }

    function feedRows(rows) {
        latestRows = rows;
        snap = P.step(snap, rows, { sortKey: sortKey, sortDir: sortDir, freeze: hold || armedKey !== "" });
        ready = true;
        refreshing = false;
        failed = false;
        const arm = P.keepArmed({ key: armedKey, action: armedAction }, snap.keys);
        if (arm.key !== armedKey) {
            armedKey = arm.key;
            armedAction = arm.action;
            disarm.stop();
        }
        const kept = {};
        for (const k of snap.keys) if (notes[k]) kept[k] = notes[k];
        if (Object.keys(kept).length !== Object.keys(notes).length) notes = kept;
        render();
    }

    function rowOf(key) {
        const r = snap.rows[key];
        return {
            key: key, port: r.port, host: r.host, proc: r.proc, what: r.what, project: r.project,
            title: r.title, pid: r.pid, start: r.start, age: r.age, agent: r.agent, parentApp: r.parentApp,
            memBytes: r.memBytes, cpu: r.cpu, local: r.local, monogram: r.monogram, scope: r.scope,
            memText: r.memText, sub: r.sub, openable: r.openable, note: notes[key] || ""
        };
    }

    function render() {
        total = snap.keys.length;
        const next = F.pick(snap.keys, snap.rows, filter, F.portFields);
        for (const op of P.diff(shown, next)) {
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
        const r = P.press({ key: armedKey, action: armedAction }, key, action);
        armedKey = r.armed.key;
        armedAction = r.armed.action;
        if (armedKey !== "") disarm.restart(); else disarm.stop();
        if (r.fire) {
            const row = snap.rows[key];
            if (row) stop(row.pid, row.start, action === "force", name, key);
        }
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
        const row = snap.rows[key];
        if (row) stop(row.pid, row.start, action === "force", name, key);
    }

    function stop(pid, start, force, name, rowKey) {
        pid = Math.trunc(Number(pid));
        start = Math.trunc(Number(start));
        if (!(pid > 0) || !(start >= 0) || ender.running) return;
        const key = rowKey || (pid + ":" + start);
        const row = snap.rows[key];
        const next = Object.assign({}, notes);
        next[key] = force ? "Quitting…" : "Stopping…";
        notes = next;
        ender.key = key;
        ender.name = name || (row ? row.title : "server");
        ender.command = [Paths.bin + "/kuwai-procs", "--end", String(pid), "--start", String(start)].concat(force ? ["--force"] : []);
        ender.running = true;
        render();
    }

    function ended(key, name, result) {
        const text = P.outcome(result, name);
        const next = Object.assign({}, notes);
        if (text) next[key] = text;
        else delete next[key];
        notes = next;
        render();
    }

    function openUrl(port, host) {
        const h = String(host || "").trim().toLowerCase();
        const target = /^127\.(?!0\.0\.1$)\d+\.\d+\.\d+$/.test(h) ? h : "localhost";
        const url = "http://" + target + ":" + Math.trunc(Number(port));
        if (Links.safeLink(url)) Apps.open(url);
    }

    Timer { id: disarm; interval: Theme.undoMs; onTriggered: { root.armedKey = ""; root.armedAction = ""; } }

    readonly property bool polling: watchers > 0 && !failed && !staged
    TickListener {
        every: "second"
        running: root.polling && root.polls < 2
        triggeredOnStart: true
        onTriggered: if (!poll.running) poll.running = true
    }
    TickListener {
        every: "fiveSeconds"
        running: root.polling
        triggeredOnStart: root.polls >= 2
        onTriggered: if (!poll.running) poll.running = true
    }

    Timer {
        interval: Theme.panelForgetMs
        running: root.watchers === 0 && root.ready
        onTriggered: root.clear()
    }

    Process {
        id: poll
        command: [Paths.bin + "/kuwai-ports"]
        stdout: StdioCollector { id: collected }
        onExited: (code, status) => {
            if (root.watchers === 0 || root.staged) return;
            if (code !== 0) root.failed = true;
            else { root.polls++; root.feedText(collected.text); }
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
