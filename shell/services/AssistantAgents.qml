pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "ai/agents.mjs" as A
import "../config/agentRegistry.mjs" as R

Singleton {
    id: root
    readonly property string bin: Paths.bin + "/kuwai-chat"
    property bool pinned: false
    property var found: []
    property bool looked: false
    property var offers: ({})
    property var limits: ({})
    property var problem: null
    property bool ready: false
    property bool starting: false
    readonly property var offered: found.filter(a => !R.agentOff(AgentPrefs.off, a.id))

    signal said(var ev)
    signal ended()

    function stateOf(agent) { const a = offered.find(x => x.id === agent); return a ? a.state : ""; }
    function usable(agent) { return agent === "" || stateOf(agent) === "ready"; }
    function model(agent, id) { return A.modelOf(offers[agent], id); }
    function modelName(agent, id) { return A.modelName(agent, id, offers[agent]); }
    function whoLine(agent, id) { return A.whoLine(agent, model(agent, id)); }
    function goesLine(agent, id) { return A.goesLine(agent, model(agent, id)); }
    function blocked(agent) {
        if (!agent) return null;
        const state = stateOf(agent), p = problem;
        if (looked && state !== "ready") return trouble(agent, state || "off", "", 0);
        return p && p.agent === agent ? trouble(agent, p.reason, p.error, p.resetsAt) : null;
    }
    function when(ms) {
        const d = new Date(ms), days = Dates.dayOffset(d);
        return days <= 0 ? Dates.time(d) : days < 7 ? Dates.weekdayTime(d) : Dates.dayMonth(d);
    }
    function trouble(agent, reason, said, resetsAt) { return A.trouble(agent, reason, said, resetsAt || 0, root.when); }
    function limitLine(agent) {
        const own = limits[agent];
        const known = own ? own : agent === "codex" && (Limits.accountsBy.codex || []).length === 1
            ? Limits.accountsBy.codex[0].windows.map(w => ({ used: w.used, resetsAt: w.resetsAt })) : null;
        return A.limitLine(known, Date.now(), root.when);
    }
    function rows(agent, id, query) { return A.pickerRows(offered, offers, { agent: agent, model: id }, query); }

    function look() { if (!pinned && !finder.running) finder.running = true; }
    function signIn(agent) {
        if (!A.known(agent)) return;
        waited = 0;
        signing = agent;
        waiting.restart();
        Assistant.hide();
        Apps.run([Paths.bin + "/kuwai-term", "--title", "Sign in to " + A.nameOf(agent), "--hold", "--"].concat(A.AGENTS[agent].login));
    }

    property string signing: ""
    property int waited: 0
    Timer {
        id: waiting
        interval: 4000
        repeat: true
        onTriggered: {
            if (++root.waited > 75) stop();
            else root.look();
        }
    }

    function start(agent, chat, mode) {
        if (pinned || !A.known(agent)) return;
        const want = [agent, mode === "agent" ? String(chat || "chat") : "chat", mode === "agent" ? "agent" : "chat"];
        const key = want.join(" ");
        lease.restart();
        if (key === (runner.next.length ? runner.next : runner.now).join(" ")) return;
        problem = null;
        if (runner.running) { stop(); runner.next = want; }
        else runner.begin(want);
    }
    function send(msg) {
        lease.restart();
        if (ready && !runner.dropped) runner.write(JSON.stringify(msg) + "\n");
        else runner.held = runner.held.concat([msg]);
    }
    function stop() {
        ready = false;
        starting = false;
        runner.next = [];
        runner.held = [];
        if (!runner.running) return;
        runner.dropped = true;
        runner.now = [];
        runner.running = false;
    }

    Process {
        id: finder
        command: [root.bin, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.pinned) return;
                root.found = A.readSurvey(text);
                root.looked = true;
                if (root.problem && root.problem.reason === "signed-out" && root.stateOf(root.problem.agent) === "ready") {
                    root.problem = null;
                    OllamaService.warm();
                }
                if (root.signing && root.stateOf(root.signing) === "ready") {
                    const who = root.signing;
                    root.signing = "";
                    waiting.stop();
                    OllamaService.signedIn(who);
                }
            }
        }
    }

    Process {
        id: runner
        property var now: []
        property var next: []
        property var held: []
        property bool dropped: false
        function begin(want) {
            now = want;
            next = [];
            dropped = false;
            root.starting = true;
            runner.command = ["setpriv", "--pdeathsig", "TERM", "--", root.bin, "run"].concat(want);
            running = true;
        }
        stdinEnabled: true
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => {
                let ev;
                try { ev = JSON.parse(line); } catch (e) { return; }
                if (!ev || runner.dropped) return;
                if (ev.type === "agent.ready") {
                    root.offers = Object.assign({}, root.offers, { [runner.now[0]]: A.readOffer(ev) });
                    root.ready = true;
                    root.starting = false;
                    runner.held.forEach(m => runner.write(JSON.stringify(m) + "\n"));
                    runner.held = [];
                } else if (ev.type === "agent.limits") {
                    root.limits = Object.assign({}, root.limits, { [runner.now[0]]: ev.limits });
                } else if (ev.type === "agent.failed") {
                    root.problem = { agent: runner.now[0], reason: String(ev.reason || ""), error: String(ev.error || ""), resetsAt: Number(ev.resetsAt) || 0 };
                    if (ev.reason === "signed-out") root.look();
                }
                root.said(ev);
            }
        }
        onExited: {
            const want = next, dropped = runner.dropped;
            root.ready = false;
            root.starting = false;
            now = [];
            if (want.length) { const held = runner.held; begin(want); runner.held = held; return; }
            runner.held = [];
            if (!dropped) root.ended();
        }
    }

    Timer {
        id: lease
        interval: 60000
        onTriggered: {
            if (Assistant.open || OllamaService.streaming) restart();
            else root.stop();
        }
    }
}
