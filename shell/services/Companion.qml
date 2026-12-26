pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import qs.config
import "companionReactions.mjs" as M

Singleton {
    id: root

    readonly property bool on: Settings.desktopCompanion
    readonly property bool silent: M.SILENT_DEFAULT
    property var cue: null
    property int seq: 0
    property string screen: ""
    property var memory: M.blank()
    property var undo: null
    property string why: ""
    property var staged: null
    property int activeStages: 0
    property int animatingStages: 0
    property int lingerTimers: 0
    property int denLookTimers: 0
    property string activePlace: ""

    readonly property int timersRunning: (until.running ? 1 : 0) + (save.running ? 1 : 0) + animatingStages + lingerTimers + denLookTimers

    readonly property string barred: staged ? "" : M.blocked({
        sharing: !Notifs.shareKnown || Notifs.sharing,
        recording: Clipboard.recSince > 0,
        film: Notifs.fullscreenNow,
        away: Saver.away || Saver.sessionAway,
        muted: Notifs.muted,
        voice: DictationLive.commanding || KuuLive.hasPill,
        asking: !!ActConfirm.prompt || Island.authShowing || Notifs.centerOpen
    })
    onBarredChanged: if (barred && !staged) drop()
    onOnChanged: {
        agentSeen = null;
        volSeen = null;
        batSeen = null;
        if (!on && !staged) drop();
    }

    function show(next, where) {
        if (!M.takes(cue, next)) return false;
        screen = where || Screens.focusedName;
        seq++;
        cue = next;
        if (next.hold > 0) { until.interval = next.hold; until.restart(); } else until.stop();
        return true;
    }
    function drop() { until.stop(); cue = null; undo = null; }
    function clearStage() { staged = null; drop(); }
    function refuse(reason) {
        why = reason;
        if (undo) { memory = undo; save.restart(); }
        drop();
    }
    function hear(news, where) {
        if (!on) { why = "off"; return false; }
        if (!Moments.armed && !staged) { why = "warming"; return false; }
        const r = M.decide(on, memory, news, barred, Date.now());
        why = r.why;
        if (!r.cue || !M.takes(cue, r.cue)) return false;
        const before = memory;
        if (show(r.cue, where) && r.memory !== before) { memory = r.memory; undo = before; save.restart(); }
        return true;
    }
    function maybeLateNight() {
        if (!on || barred || !Moments.armed) return;
        const n = M.nightCheck(Date.now(), Settings.sleepAt);
        if (n.late && memory.nightDay !== n.cycleDay && !cue) hear({ kind: "late_night", key: n.cycleDay }, "");
    }
    function stage(reactionId, opts) {
        const o = opts || {};
        const spec = M.BY_ID[reactionId];
        if (!spec) return false;
        staged = { place: o.place || "", at: o.at, leaving: o.leaving === true };
        const extra = {};
        if (typeof o.level === "number") extra.level = o.level;
        if (o.critical === true) extra.critical = true;
        if (typeof o.hold === "number") extra.hold = o.hold;
        if (o.still === true) extra.act = "";
        const next = M.cueFor(spec, extra);
        next.rank = 9;
        screen = o.screen || Screens.focusedName;
        seq++;
        cue = next;
        if (next.hold > 0 && o.at === undefined) { until.interval = next.hold; until.restart(); } else until.stop();
        return true;
    }
    function stats() {
        return {
            on: on,
            silent: silent,
            reaction: cue ? cue.reaction : "",
            pose: cue ? cue.pose : "",
            place: activePlace,
            stageLoaded: activeStages > 0,
            activeStages: activeStages,
            animatingStages: animatingStages,
            lingerTimers: lingerTimers,
            timersRunning: timersRunning,
            untilRunning: until.running,
            saveRunning: save.running,
            denLookTimers: denLookTimers,
            idleWatchEnabled: longIdle.enabled,
            reducedMotion: Theme.reduceMotion,
            barred: barred,
            why: why
        };
    }

    Timer { id: until; onTriggered: root.drop() }

    FileView {
        id: kept
        path: root.on ? Paths.runtime + "/kuwai/companion.json" : ""
        atomicWrites: true
        printErrors: false
        onLoaded: root.memory = M.recall(text())
    }
    Timer { id: save; interval: Theme.settleMs; onTriggered: if (root.on) kept.setText(JSON.stringify(root.memory) + "\n") }

    property var agentSeen: null
    Connections {
        target: root.on ? Agents : null
        function onSessionsChanged() {
            const r = M.followAgents(root.agentSeen, Agents.sessions, Date.now());
            root.agentSeen = r.state;
            for (const n of r.news) root.hear(n, "");
            if (root.cue && root.cue.reaction === "agent_waiting" && !root.staged && Agents.needN === 0) root.drop();
            if (!r.news.length) root.maybeLateNight();
        }
    }
    Connections {
        target: root.on ? CommandDone : null
        function onRecentChanged() {
            const f = CommandDone.recent[CommandDone.recent.length - 1];
            if (!f) return;
            if (f.status !== 0) root.hear({ kind: "agent_failed", key: "cmd:" + (f.id || Date.now()) }, "");
            else root.hear({ kind: "agent_done", seconds: f.seconds, verified: true }, "");
        }
    }
    property real updatingSince: 0
    Connections {
        target: root.on ? Updates : null
        function onRunningChanged() {
            if (Updates.running) { root.updatingSince = Date.now(); return; }
            const took = root.updatingSince > 0 ? (Date.now() - root.updatingSince) / 1000 : 0;
            root.updatingSince = 0;
            Qt.callLater(() => {
                const ok = !!(Updates.result && Updates.result.ok);
                if (!ok) root.hear({ kind: "agent_failed", key: "upd:" + Date.now() }, "");
                else root.hear({ kind: "agent_done", seconds: took, verified: true }, "");
            });
        }
    }

    readonly property var sink: root.on ? PwState.defaultSink : null
    PwObjectTracker { objects: root.on && root.sink ? [root.sink] : [] }
    property var volSeen: null
    onSinkChanged: volSeen = null
    function checkVolume() {
        if (!root.on || !sink || !sink.audio) return;
        const r = M.followVolume(volSeen, sink.audio.volume, sink.audio.muted);
        volSeen = r.state;
        if (r.news) root.hear(r.news, "");
    }
    Connections {
        target: root.on && root.sink && root.sink.audio ? root.sink.audio : null
        function onVolumeChanged() { root.checkVolume(); }
        function onMutedChanged() { root.checkVolume(); }
    }

    property var batSeen: null
    Connections {
        target: root.on ? Battery : null
        function onPlugNews(plug) {
            const r = M.followBattery(root.batSeen, Battery.info, plug);
            root.batSeen = r.state;
            if (r.news) root.hear(r.news, "");
        }
        function onInfoChanged() {
            const r = M.followBattery(root.batSeen, Battery.info, "");
            root.batSeen = r.state;
            if (r.news) root.hear(r.news, "");
        }
    }

    IdleMonitor {
        id: longIdle
        enabled: root.on && !root.barred
        timeout: M.LONG_IDLE_S
        respectInhibitors: true
        onIsIdleChanged: {
            if (!root.on) return;
            if (isIdle) root.hear({ kind: "long_idle" }, "");
            else {
                if (root.cue && root.cue.reaction === "long_idle" && !root.staged) root.drop();
                root.maybeLateNight();
            }
        }
    }

    Connections {
        target: root.on ? Wellbeing : null
        function onSleepSaidChanged() { if (Wellbeing.sleepSaid > 0) root.maybeLateNight(); }
    }
}
