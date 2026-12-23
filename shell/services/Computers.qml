pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.config
import "computers.mjs" as Logic

Singleton {
    id: root
    property var list: []
    property bool ready: false
    property bool failed: false
    property bool probed: false
    property bool staged: false
    property var live: Logic.NOTHING
    property bool heard: false
    property var waiting: ({})
    property var put: ({})
    property real now: Date.now()
    property int watchers: 0
    readonly property var shown: list.filter(c => !c.hidden)
    readonly property var hiddenOnes: list.filter(c => c.hidden)
    readonly property var actions: list.length ? Logic.actions(shown, open, page) : []
    readonly property var capsules: Logic.capsules(live, waiting, { now: now, after: Settings.commandDoneAfter, hide: Notifs.sharing }).filter(c => put[c.name] !== c.rank)
    readonly property bool lively: Object.keys(live.computers).length > 0

    function faceOf(c) {
        return Logic.face(c, live.computers[c.name], { now: now, waiting: !!waiting[c.name], hide: Notifs.sharing, probed: probed });
    }
    function refresh() {
        if (staged || lister.running) return;
        lister.probing = watchers > 0 && ready;
        lister.running = true;
    }
    function enter() { watchers++; refresh(); }
    function leave() { watchers = Math.max(0, watchers - 1); }
    function show(rows, state) {
        staged = true;
        list = rows;
        ready = true;
        failed = false;
        probed = true;
        if (state) { live = Logic.parseLive(JSON.stringify(state)); waiting = state.waiting || {}; }
    }
    function take(text, probing) {
        const next = Logic.parseList(text);
        if (staged) return;
        failed = !next;
        if (!next) return;
        if (!probing) for (const c of next) c.up = (list.find(o => o.name === c.name) || c).up;
        list = next;
        ready = true;
        if (probing) probed = true;
    }
    function windowOf(name) {
        const row = live.computers[name], pids = row && Array.isArray(row.pids) ? row.pids : [];
        return Hyprland.toplevels.values.find(t => t && t.lastIpcObject && pids.includes(t.lastIpcObject.pid)) || null;
    }
    function open(name) {
        waiting = Logic.mark(waiting, name, false);
        Island.closeSpecial();
        const w = windowOf(name);
        if (w) Hyprland.dispatch("hl.dsp.focus({window = 'pid:" + Math.floor(Number(w.lastIpcObject.pid)) + "'})");
        else Apps.run([Paths.bin + "/kuwai-term", "--title", name, "--", Paths.bin + "/kuwai-computers", "open", name]);
    }
    function page() { Qt.callLater(() => Island.openSystem("computers")); }
    function hide(name, on) {
        if (staged) return;
        list = list.map(c => c.name === name ? Object.assign({}, c, { hidden: on }) : c);
        Quickshell.execDetached([Paths.bin + "/kuwai-computers", on ? "hide" : "show", name]);
    }
    function dismiss(name) {
        const c = capsules.find(x => x.name === name);
        if (c) put = Object.assign({}, put, { [name]: c.rank });
    }
    function hear(text) {
        if (staged) return;
        const next = Logic.parseLive(text), news = heard ? Logic.fresh(live.events, next.events) : [];
        live = next;
        heard = true;
        now = Date.now();
        const kept = {};
        for (const k of Object.keys(waiting)) if (next.computers[k]) kept[k] = true;
        waiting = kept;
        const there = {};
        for (const c of Logic.capsules(live, waiting, { now: now, after: Settings.commandDoneAfter, hide: false })) if (put[c.name] === c.rank) there[c.name] = c.rank;
        put = there;
        for (const e of news) say(e);
    }
    function say(e) {
        const front = windowOf(e.name), watching = !!front && !!Hyprland.activeToplevel && front.address === Hyprland.activeToplevel.address && !Saver.away;
        waiting = Logic.mark(waiting, e.name, e.kind === "needs" && !watching && !!live.computers[e.name]);
        if (Saver.away || !Moments.armed || Notifs.sharing || !Logic.worthSaying(e, Settings.commandDoneAfter, watching)) return;
        const go = () => root.open(e.name);
        if (e.kind !== "done") { Moments.showCard(Logic.card(e, go), 8000); return; }
        const m = Logic.finished(e);
        Moments.show(Object.assign(m, { tone: m.failed ? Theme.red : m.known ? Theme.green : Theme.textSecondary, valueTone: Theme.textSecondary, ring: -1, go: go }), m.failed ? 6500 : 4500);
    }

    FileView {
        path: Quickshell.env("XDG_RUNTIME_DIR") ? Quickshell.env("XDG_RUNTIME_DIR") + "/kuwai/computers.json" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.hear(text())
        onLoadFailed: root.hear("")
    }
    Process {
        id: lister
        property bool probing: false
        command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-computers", "list", "--json"].concat(probing ? ["--probe"] : [])
        stdout: StdioCollector { id: listed }
        onExited: {
            root.take(listed.text, probing);
            if (root.watchers > 0 && !probing && root.ready) Qt.callLater(root.refresh);
        }
    }
    Process { id: tidy; command: [Paths.bin + "/kuwai-computers", "tidy"] }
    Timer { interval: 5000; running: !root.ready && !root.staged; onTriggered: root.refresh() }
    TickListener {
        every: "minute"
        running: root.watchers > 0 || root.lively
        onTriggered: {
            root.now = Date.now();
            if (root.staged) return;
            if (root.watchers > 0) root.refresh();
            if (root.lively && !tidy.running) tidy.running = true;
        }
    }
    Connections {
        target: Hyprland
        function onActiveToplevelChanged() {
            if (!Object.keys(root.waiting).length || !Hyprland.activeToplevel) return;
            for (const name of Object.keys(root.waiting)) {
                const w = root.windowOf(name);
                if (w && w.address === Hyprland.activeToplevel.address) root.waiting = Logic.mark(root.waiting, name, false);
            }
        }
    }
}
