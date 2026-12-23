pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "../components/mayu.mjs" as M

Singleton {
    id: root

    readonly property string level: Settings.notchMoth
    readonly property bool on: level === "quiet" || level === "lively"
    property var cue: null
    property int seq: 0
    property string screen: ""
    property var memory: M.blank()
    property var undo: null
    property string why: ""
    property var staged: null

    readonly property string barred: staged ? "" : M.blocked({
        sharing: !Notifs.shareKnown || Notifs.sharing,
        recording: Clipboard.recSince > 0,
        film: Notifs.fullscreenNow,
        away: Saver.away || Saver.sessionAway,
        muted: Notifs.muted
    })
    onBarredChanged: if (barred) drop()
    onOnChanged: { seen = null; if (!on) drop(); }

    function show(next, where) {
        if (!M.takes(cue, next)) return false;
        screen = where || Screens.focusedName;
        seq++;
        cue = next;
        if (next.hold > 0) { until.interval = next.hold; until.restart(); } else until.stop();
        return true;
    }
    function drop() { until.stop(); cue = null; undo = null; }
    function refuse(reason) {
        why = reason;
        if (undo) { memory = undo; save.restart(); }
        drop();
    }
    function hear(news, where) {
        if (!on || !Moments.armed) return;
        const r = M.decide(level, memory, news, barred, Date.now());
        why = r.why;
        if (!r.cue || !M.takes(cue, r.cue)) return;
        const before = memory;
        if (show(r.cue, where)) { memory = r.memory; undo = before; save.restart(); }
    }
    function hovered(where) { hear({ kind: "hover" }, where); }
    Timer { id: until; onTriggered: root.drop() }

    FileView {
        id: kept
        path: root.on ? Paths.runtime + "/kuwai/mayu.json" : ""
        atomicWrites: true
        printErrors: false
        onLoaded: root.memory = M.recall(text())
    }
    Timer { id: save; interval: Theme.settleMs; onTriggered: if (root.on) kept.setText(JSON.stringify(root.memory) + "\n") }

    property var seen: null
    Connections {
        target: root.on ? Agents : null
        function onSessionsChanged() {
            const r = M.follow(root.seen, Agents.sessions, Date.now());
            root.seen = r.seen;
            for (const n of r.news) root.hear(n, "");
            if (root.cue && root.cue.pose === "needs" && root.cue.rank === 3 && Agents.needN === 0) root.drop();
        }
    }
    Connections {
        target: root.on ? CommandDone : null
        function onRecentChanged() {
            const f = CommandDone.recent[CommandDone.recent.length - 1];
            if (f) root.hear({ kind: "done", seconds: f.seconds, failed: f.status !== 0 }, "");
        }
    }
    property real updatingSince: 0
    Connections {
        target: root.on ? Updates : null
        function onRunningChanged() {
            if (Updates.running) { root.updatingSince = Date.now(); return; }
            const took = root.updatingSince > 0 ? (Date.now() - root.updatingSince) / 1000 : 0;
            root.updatingSince = 0;
            Qt.callLater(() => root.hear({ kind: "done", seconds: took, failed: !(Updates.result && Updates.result.ok) }, ""));
        }
    }

    readonly property bool voices: on && !Settings.voiceCompanion && !DictationLive.hidden && !barred
    readonly property var voiceCue: voices ? M.voice(DictationLive.phase, spoken) : null
    readonly property string voicePose: voiceCue ? voiceCue.pose : ""
    onVoicePoseChanged: {
        if (voicePose) show(voiceCue, DictationLive.screen);
        else if (cue && cue.rank === 4) drop();
    }
    property bool spoken: false
    FileView {
        path: root.voices ? DictationLive.dir + "/wake-speaking.json" : ""
        watchChanges: root.voices
        printErrors: false
        onFileChanged: reload()
        onLoadFailed: root.spoken = false
        onLoaded: {
            let left = 0;
            try { left = JSON.parse(text()).at_ms + 7000 - Date.now(); } catch (e) {}
            root.spoken = left > 0 && left <= 7000;
            if (root.spoken) { quietSoon.interval = left; quietSoon.restart(); }
        }
    }
    Timer { id: quietSoon; onTriggered: root.spoken = false }
}
