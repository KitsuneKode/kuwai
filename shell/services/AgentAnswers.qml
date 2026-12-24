pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.config
import "../config/agentRegistry.mjs" as R
import "approvals.mjs" as Ap
import "agentAnswers.mjs" as L

Singleton {
    id: root

    property var on: []
    property var state: L.NONE
    readonly property var asks: state.asks
    readonly property var answers: {
        const out = {};
        for (const id in state.answers) {
            const a = state.answers[id];
            out[id] = { busy: a.busy, done: a.done, why: a.why ? Ap.failure(a.why) : "" };
        }
        return out;
    }
    readonly property bool listening: !pinned && on.length > 0 && !Saver.sessionAway

    function askFor(session) { return session && session.hook ? L.askFor(state, String(session.hook.id || "")) : null; }
    function overlay(feed) { return L.overlay(feed, state); }

    function whereIs(ask) {
        const windows = Hyprland.toplevels.values.filter(t => t.lastIpcObject).map(t => ({ pid: t.lastIpcObject.pid, address: t.address }));
        return { away: Saver.sessionAway, on: on, off: R.agentOff(AgentPrefs.off, ask.agent), elsewhere: !!(ask.pane && Kittymux.asks[ask.pane]),
                 seen: L.seenIn(windows, ask.ancestors, String(Hyprland.activeToplevel?.address || "")) };
    }
    function review() {
        if (pinned || !state.asks.length) return;
        const r = L.settle(state, a => whereIs(a));
        state = r.state;
        for (const x of r.say) say(x);
    }
    function answer(id, choice, what) {
        const r = L.answered(state, String(id), String(choice), String(what));
        state = r.state;
        if (r.say) say(r.say);
    }
    function say(x) { if (helper.running) helper.write(JSON.stringify(x) + "\n"); }

    readonly property string activeAddress: String(Hyprland.activeToplevel?.address || "")
    onActiveAddressChanged: review()
    readonly property var watched: [AgentPrefs.off, Kittymux.asks, on]
    onWatchedChanged: review()
    readonly property string waiting: state.asks.filter(a => !state.held[a.id]).map(a => a.id).join(" ")
    onWaitingChanged: if (waiting !== "") { Hyprland.refreshToplevels(); look.restart(); }
    Timer { id: look; interval: Theme.settleMs; onTriggered: root.review() }
    readonly property bool told: Object.values(state.answers).some(a => !a.busy)
    Timer { interval: Theme.answerMs * 2; running: root.told; onTriggered: root.state = L.tidied(root.state) }

    FileView {
        path: Paths.stateHome + "/kuwai/agent-answers.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.on = L.allowedAgents(text())
        onLoadFailed: root.on = []
    }
    StreamWatch {
        id: helper
        description: "agent answers"
        wanted: root.listening
        command: ["setpriv", "--pdeathsig", "TERM", "--", Paths.bin + "/kuwai-agent-ask", "serve"]
        stdinEnabled: true
        onDisconnected: root.state = L.lost(root.state)
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => root.state = L.heard(root.state, line)
        }
    }

    property bool pinned: false
    property var agents: []
    property string changing: ""
    property string trouble: ""
    readonly property bool ready: agents.length > 0
    function refresh() { if (!pinned && !lister.running) lister.running = true; }
    function set(id, yes) {
        if (changing !== "") return;
        changing = id;
        trouble = "";
        changer.command = [Paths.bin + "/kuwai", "agents", "connect", id, yes ? "--answer" : "--no-answer"];
        changer.running = true;
    }
    Process {
        id: lister
        command: [Paths.bin + "/kuwai", "agents", "list", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    if (Array.isArray(d) && !root.pinned) root.agents = d.filter(a => a && a.installed);
                } catch (e) {}
            }
        }
        onExited: root.changing = ""
    }
    Process {
        id: changer
        onExited: code => {
            const a = root.agents.find(x => x.id === root.changing);
            root.trouble = code === 0 ? "" : (a ? a.name : "The agent") + "’s settings couldn’t be changed, so everything is as it was.";
            lister.running = true;
        }
    }
}
