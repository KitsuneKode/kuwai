pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.config
import "agents.mjs" as A
import "finished.mjs" as Inbox

Singleton {
    id: root

    property real now: Date.now()
    TickListener {
        every: "minute"
        running: root.tally.limited > 0 || root.tally.needs > 0 || root.desktopFeed.length > 0
        triggeredOnStart: true
        onTriggered: root.now = Date.now()
    }

    readonly property string desktopPath: Paths.stateHome + "/kuwai/desktop-agents.json"
    readonly property string hookBin: Paths.bin + "/kuwai-agent-hook"
    property bool desktopPinned: false
    property var desktopFeed: []
    property bool desktopReady: false
    property string lastDesktopJson: ""
    readonly property bool away: Saver.sessionAway
    onAwayChanged: if (!away) {
        now = Date.now();
        if (!desktopPinned) {
            if (desktopReady) desktopFile.reload();
            if (!desktopInit.running) desktopInit.running = true;
        }
    }
    function applyDesktop(list) {
        const sig = JSON.stringify(list);
        if (sig === lastDesktopJson) return;
        lastDesktopJson = sig;
        desktopFeed = list;
    }
    Process {
        id: desktopInit
        command: [root.hookBin, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.desktopPinned) {
                    try {
                        const d = JSON.parse(text);
                        if (Array.isArray(d)) root.applyDesktop(d);
                    } catch (e) {}
                }
                root.desktopReady = true;
            }
        }
    }
    FileView {
        id: desktopFile
        path: root.desktopReady ? root.desktopPath : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            if (root.desktopPinned) return;
            try {
                const d = JSON.parse(text());
                if (d && Array.isArray(d.agents)) root.applyDesktop(d.agents);
                else if (Array.isArray(d)) root.applyDesktop(d);
            } catch (e) {}
        }
    }
    Component.onCompleted: { doneKeys = Inbox.restore(saved.text()); desktopInit.running = true; }
    Timer {
        interval: 20000; repeat: true
        running: !root.away && !root.desktopPinned && root.desktopFeed.some(d => d && ["working", "waiting", "needs"].includes(d.state))
        onTriggered: if (!desktopInit.running) desktopInit.running = true
    }

    readonly property var hooks: AgentAnswers.overlay(desktopFeed).filter(d => d && d.id && d.state && d.state !== "ready" && d.updated_at > 0 && root.now / 1000 - d.updated_at <= Math.min(Number(d.ttl) || 1800, 1800))

    readonly property var panes: {
        const events = Kittymux.attention || [];
        return Kittymux.everyPane.map(r => {
            const ev = events.find(e => e.severity === "needs-you" && String(e.pid) === String(r.pid) && String(e.w) === r.w);
            const blocked = r.state === "error" || r.state === "limited";
            return {
                key: r.key, agent: r.agent, title: r.title, account: r.account || "",
                state: ev && !blocked ? "waiting" : r.state || (r.working ? "working" : ""),
                needs: !blocked && (r.needs || !!ev), working: r.working, ask: !blocked && !!Kittymux.askFor(r),
                since: r.since || 0, limitReset: r.limitReset || 0, event: ev ? ev.id : "", action: r.action,
                pid: r.pid || "", w: r.w || "", where: r.where || "", question: r.question || "", raw: r
            };
        });
    }
    readonly property var everySession: A.withResets(A.sessions(Inbox.paneResults(panes, Kittymux.inbox.events || []), T3Code.current ? T3Code.everyItem : [], hooks, { home: Quickshell.env("HOME") || "" }), Limits.windows, Limits.now)
    readonly property var sessions: Inbox.unread(AgentPrefs.sessions(everySession), doneKeys)
    readonly property var desktop: sessions.filter(s => s.src === "desktop").map(s => s.hook)
    readonly property var tally: A.counts(inbox)
    property var previous: ({})
    property var delivered: ({})
    property int told: 0
    readonly property real openedAt: Date.now()
    onSessionsChanged: settle.restart()
    Timer {
        id: settle
        interval: Theme.settleMs
        onTriggered: root.publish()
    }
    function claim(key, state) {
        const last = delivered[key], now = Date.now();
        if (last && last.state === state && now - last.at < 15000) return false;
        delivered[key] = { state, at: now };
        return true;
    }
    function publish() {
        const changes = A.transitions(previous, sessions, openedAt);
        previous = changes.current;
        for (const key of Object.keys(delivered))
            if (previous[key] === "working" || Date.now() - delivered[key].at > 15000) delete delivered[key];
        if (away || !Moments.armed || desktopPinned || Settings.bar !== "island" || Settings.islandTucked) return;
        for (const x of changes.next) {
            if (!A.oursToSay(x, Moments.splitOwnsNeeds) || inFront(x) || !claim(x.key, x.state)) continue;
            told++;
            const needs = x.state === "needs", failed = x.state === "error", spent = x.state === "limited";
            const label = Kittymux.agentLabel(x.agent);
            Moments.show({ kind: "agent", glyph: "robot", image: AgentArt.mark(x.agent), label,
                value: needs ? "Needs you" : failed ? "Failed" : spent ? "Hit a limit" : "Finished", ring: -1,
                tone: needs || spent ? Theme.orange : failed ? Theme.red : Theme.green, asks: needs,
                go: () => { if (!root.go(x)) Island.open("agents", "", "pointer"); } }, Theme.markNewsMs);
        }
    }
    function goProvider(driver) {
        const candidates = sessions.filter(s => A.providerId(s.agent) === A.providerId(driver));
        if (candidates.length !== 1 || !go(candidates[0])) Island.open("usage", "", "pointer");
    }
    readonly property bool privateView: Saver.locked || Notifs.sharing
    property var doneKeys: []
    property var undoKeys: []
    property bool pending: false
    property bool saveFailed: false
    FileView {
        id: saved
        path: Paths.stateHome + "/kuwai/finished.json"
        printErrors: false
        blockLoading: true
    }
    function finish(keys) {
        if (!keys.length || privateView) return;
        doneKeys = Inbox.changeAll(doneKeys, keys, true);
        undoKeys = undoKeys.concat([keys]).slice(-32);
        save();
    }
    function remember(key) { if (key) finish([key]); }
    function undo() {
        if (!undoKeys.length || privateView) return;
        doneKeys = Inbox.changeAll(doneKeys, undoKeys[undoKeys.length - 1], false);
        undoKeys = undoKeys.slice(0, -1);
        save();
    }
    function save() {
        pending = true;
        if (!writer.running) writer.running = true;
    }
    property real lookedAt: 0
    property var seenKeys: []
    function look(keys) {
        if (!keys.length || privateView || away) return;
        seenKeys = Inbox.changeAll(seenKeys, keys, true);
        lookedFile.setText(JSON.stringify({ at: lookedAt, keys: seenKeys }));
    }
    FileView {
        id: lookedFile
        path: Paths.stateHome + "/kuwai/agents-looked.json"
        printErrors: false
        blockLoading: true
        onLoaded: {
            try {
                const d = JSON.parse(text());
                root.lookedAt = Number(d.at) || 0;
                root.seenKeys = Inbox.restore(JSON.stringify(d.keys));
            } catch (e) {}
        }
    }
    Process {
        id: writer
        command: ["python3", Paths.root + "/lib/kuwai_finished.py"]
        stdinEnabled: true
        onStarted: {
            write(JSON.stringify(root.doneKeys));
            root.pending = false;
            stdinEnabled = false;
        }
        onExited: code => {
            stdinEnabled = true;
            root.saveFailed = code !== 0;
            if (root.pending && code === 0) Qt.callLater(() => writer.running = true);
        }
    }
    readonly property var inbox: Inbox.requests(sessions, T3Code.liveItems)
    readonly property int t3FailedCount: sessions.filter(s => s.src === "t3" && s.state === "error").length
    readonly property var freshResults: Inbox.fresh(sessions, lookedAt, seenKeys)
    readonly property int finished: freshResults.length
    readonly property var restItems: inbox.filter(s => s.state !== "done" || freshResults.includes(s))
    readonly property var head: A.headlineOf(inbox, finished, 0, 0)
    readonly property var next: A.targetOf(sessions)
    readonly property var failedList: A.failedOf(sessions)
    readonly property var nextError: failedList.length ? failedList[0] : null
    readonly property var items: A.ranked(sessions)
    readonly property int needN: tally.needs
    readonly property int workN: tally.working
    function stack(only) { return A.stackList(inbox, only); }
    function providerId(name) { return A.providerId(name); }
    readonly property var extraLimited: A.limitedOf(sessions).map(it => ({
        key: it.key,
        id: A.providerId(it.agent),
        brand: AgentArt.mark(it.agent),
        tint: String(Theme.brandTint[it.agent] || Theme.red),
        name: Kittymux.agentLabel(it.agent),
        account: it.account || "",
        resetsAt: it.reset || 0,
        windowLabel: it.t3?.workspaceCredits ? "Workspace credits" : "Limit",
        source: it.src
    }))

    function t3Agent(p) { return A.t3Agent(p); }
    function stackMarks(list, max) { return A.stackMarks(list, max); }
    function stateGlyph(key) { return A.stateGlyph(key); }
    function backIn(at) { return A.until(at, Date.now()); }

    function windowOf(it) {
        const raw = String((it && (it.windowClass || it.window_class)) || "");
        const names = raw.replace(/^\^\(?/, "").replace(/\)?\$$/, "").replace(/\\/g, "").split("|").filter(n => n);
        const windows = Hyprland.toplevels.values.filter(t => t.lastIpcObject).map(t => t.lastIpcObject);
        return A.terminalAddress(windows, it.ancestors || it.hook?.ancestors || [], names);
    }
    function inFront(it) {
        const here = String(Hyprland.activeToplevel?.address || "").replace(/^0x/, "");
        return here !== "" && windowOf(it).replace(/^0x/, "") === here;
    }
    function focusDesktop(it) {
        const address = windowOf(it);
        if (!/^0x[0-9a-fA-F]+$/.test(address)) return false;
        Island.closeSpecial();
        Hyprland.dispatch("hl.dsp.focus({window = [[address:" + address + "]]})");
        return true;
    }

    function go(it) {
        if (!it) return false;
        if (it.src === "t3") {
            if (!T3Code.alive || (it.t3?.env && it.t3.env !== T3Code.env)) return false;
            T3Code.openThread(it.t3?.openThread || it.thread);
        }
        else if (it.src === "desktop") {
            if (!focusDesktop(it)) return false;
            remember(Inbox.runKey(it));
        }
        else if (it.event) Kittymux.jumpEvent(it.event);
        else if (it.action) { Kittymux.act(it.action); remember(Inbox.runKey(it)); }
        else return false;
        return true;
    }

    function goNeeds() {
        if (Island.panel !== "") Island.close();
        if (!go(next)) Island.open("agents", "", "key");
    }

    function goError() {
        if (Island.panel !== "") Island.close();
        if (!go(nextError)) Island.open("agents", "", "key");
    }

    IpcHandler {
        target: "agents"
        function go(): void { root.goNeeds(); }
        function state(): string {
            return JSON.stringify({
                head: root.head,
                tally: root.tally,
                runs: root.sessions.filter(x => x.key).reduce((all, x) => { all[String(x.key)] = x.state || ""; return all; }, {}),
                told: root.told,
                noticesReady: Moments.armed,
                noticeVisible: Moments.now?.kind === "agent" && !!Moments.now.go,
                desktop: root.desktop.length,
                answers: { from: AgentAnswers.on, asking: AgentAnswers.asks.filter(a => AgentAnswers.askFor({ hook: { id: a.sid } }) === a).length },
                next: !root.privateView && root.next ? { src: root.next.src, word: root.next.word, title: root.next.title, who: Kittymux.agentLabel(root.next.agent) } : null
            });
        }
    }
}
