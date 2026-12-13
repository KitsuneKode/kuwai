pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import qs.config
import "dictationLive.mjs" as D
import "../modules/voxtype/voxRing.mjs" as VoxRing

Singleton {
    id: root

    readonly property string dir: Paths.runtime + "/voxtype"
    property string pressGuess: ""
    property real pressAt: 0
    property real lastTapAt: 0
    property bool dead: false
    readonly property string state: dead ? "idle" : pressGuess !== "" ? pressGuess : Activities.voxState
    readonly property bool listening: D.listening(state)
    readonly property bool hosts: Settings.dictationPill === "island"

    property string takeId: ""
    property real since: 0
    property string app: ""
    property string targetClass: ""
    property string screen: ""
    property string seatScreen: ""
    readonly property string takeScreen: seatScreen !== "" && Screens.present(seatScreen) ? seatScreen : Screens.focusedName || screen
    property bool privateTake: false
    property bool fieldTake: false
    property bool wordsOpen: false
    property string final: ""
    property var ending: null
    property var queuedEnding: null
    property var prevTake: null
    property var keptPeek: null
    property var keptMoment: null
    property bool armed: false
    property real lastAt: 0
    property var doing: null
    property string doTake: ""
    property var pending: []
    property real now: Date.now()
    property real lastSpeech: 0
    property real lastSignal: 0
    property bool bringFailed: false
    property var level: VoxRing.quiet()
    property var hist: []
    property var bars: D.bars([])

    readonly property bool hidden: privateTake || sensitiveFile.here || Notifs.sharing
    property bool staged: false
    readonly property real elapsed: listening && since > 0 ? Math.max(0, now - since) : 0
    property bool muted: false
    Binding on muted { when: !root.staged; value: root.listening && !!root.heard && !!root.heard.audio && root.heard.audio.muted }
    property bool quiet: false
    Binding on quiet { when: !root.staged; value: root.listening && D.tooQuiet({ elapsed: root.elapsed, text: Activities.voxText, lastSpeech: root.lastSpeech, now: root.now }) }
    property bool silent: false
    Binding on silent { when: !root.staged; value: root.listening && D.micSilent({ feeding: voice.enabled && !!root.heard, elapsed: root.elapsed, lastSignal: root.lastSignal }) }
    readonly property string phase: D.phase({ state: state, muted: muted, silent: silent, quiet: quiet, ending: ending, command: doing ? doing.state : "" })
    readonly property bool onStage: phase !== ""
    readonly property bool inIsland: (hosts && onStage) || waking
    readonly property bool live: D.LIVE.indexOf(phase) >= 0
    readonly property bool writing: phase === "writing"
    readonly property bool commanding: D.COMMAND_LIVE.indexOf(phase) >= 0
    readonly property bool waking: !!doing && doing.state === "wake" && phase === "do-listening"
    readonly property bool working: writing || phase === "do-working"
    readonly property bool asking: phase === "do-ask"
    readonly property var seen: hidden ? D.redact(ending) : ending
    readonly property var seenDoing: hidden ? D.redact(doing) : doing
    readonly property var after: D.afterTake(phase, hidden)
    property var cleaned: null
    property int cleanMs: -1
    readonly property string endedTake: ending && ending.take ? String(ending.take) : takeId
    readonly property string source: hidden || !(phase === "delivered" || phase === "clipboard" || phase === "untyped") ? "" : D.cleanupSource(cleaned, endedTake, cleanMs)
    readonly property var told: commanding ? ({ heard: hidden || waking ? "" : Activities.voxText }) : seen
    property bool warm: false
    Binding on warm { when: !root.staged; value: !Activities.voxActive && Activities.voxStreams.length > 0 }
    readonly property int queued: D.waiting(pending, state, takeId)
    readonly property var shown: hosts && !waking ? D.words({ phase: phase, hidden: hidden, inField: fieldTake || Activities.voxInField, open: wordsOpen, text: Activities.voxText, final: final, hint: seen ? seen.hint : [], options: seen ? seen.options : [], heard: seen ? seen.heard : "", ask: seenDoing && seenDoing.ask ? seenDoing.ask : "", what: seen && seen.what ? seen.what : "", verb: seen ? seen.verb : "" })
                                       : ({ mode: phase === "recovered" ? "note" : "", text: phase === "recovered" ? "Click to bring it back" : "" })
    readonly property string said: waking ? (Settings.voiceCompanion ? "Say a command" : "Try \"show displays\"") : bringFailed && phase === "recovered" ? "Nothing to bring back" : D.said(phase, app, ending && ending.limit ? "limit" : "", told)
    readonly property string saidPrivate: D.said("private-listening", app, "")
    readonly property string clock: D.clock(elapsed)
    readonly property string glyph: D.glyph(phase, ending ? ending.verb : "")
    readonly property color tone: D.tone(phase) === "quiet" ? Theme.textSecondary : Theme.dictation[D.tone(phase)]
    readonly property string fullText: hidden || waking || ((fieldTake || Activities.voxInField) && !commanding) ? "" : (live || working || commanding ? Activities.voxText : phase === "delivered" || phase === "clipboard" ? final : "")

    function wordsHere(screenName) {
        const on = screen === "" ? "" : (Screens.present(screen) ? screen : Screens.focusedName);
        return shown.mode !== "" && (on === "" || on === screenName);
    }

    property string lastState: "idle"
    onStateChanged: {
        const s = state, was = lastState;
        lastState = s;
        if (D.listening(s) && !D.listening(was)) begin(was);
        if (s === "idle" || s === "") { pending = []; if (was !== "idle" && was !== "") endGrace.restart(); }
    }
    Connections {
        target: Activities
        function onVoxStateChanged() {
            if (root.pressGuess !== "") { root.pressGuess = ""; pressEnd.stop(); }
            root.dead = false;
            if (D.listening(Activities.voxState) && root.armed) root.adopt();
        }
        function onVoxInFieldChanged() { if (Activities.voxInField && Activities.voxActive) root.fieldTake = true; }
        function onVoxTextChanged() { root.gateWords(); }
        function onVoxStreamsChanged() { if (root.listening && !root.staged && Activities.voxActive && Activities.voxStreams.length === 0) root.checkAlive(); }
    }
    Connections {
        target: Notifs
        function onPeekChanged() { if (Notifs.peek !== root.keptPeek) root.keptPeek = null; }
    }
    Connections {
        target: Moments
        function onNowChanged() { if (Moments.now !== root.keptMoment) root.keptMoment = null; }
    }
    Connections {
        target: Saver
        function onLockedChanged() {
            if (!Saver.locked || root.staged) return;
            root.pressGuess = "";
            if (root.waking || Activities.voxActive) root.cancel();
        }
    }
    Component.onCompleted: { lastState = state; if (listening) begin("idle"); }

    function begin(was) {
        if (doing && doing.state === "wake") { doing = null; doLiveEnd.stop(); }
        if (!D.listening(was) && was !== "transcribing") keep();
        else { keptPeek = null; keptMoment = null; }
        if (takeId && since > 0) prevTake = { id: takeId, since: since };
        armed = pressGuess !== "";
        since = armed ? pressAt : Activities.voxSince > 0 ? Activities.voxSince : Date.now();
        now = Date.now();
        ending = null;
        queuedEnding = null;
        endHold.stop();
        endGrace.stop();
        final = "";
        fieldTake = Activities.voxInField;
        wordsOpen = false;
        wordsWait.stop();
        lastSpeech = 0;
        lastSignal = 0;
        bringFailed = false;
        level = VoxRing.quiet();
        hist = [];
        bars = D.bars([]);
        const m = Hyprland.focusedMonitor;
        screen = m && m.name ? m.name : Screens.focusedName || "";
        privateTake = sensitiveFile.present();
        if (armed) {
            const t = Hyprland.activeToplevel;
            targetClass = t ? String((t.lastIpcObject && t.lastIpcObject.class) || (t.wayland && t.wayland.appId) || "") : "";
            app = appFor(targetClass);
        } else adopt();
    }
    function keep() {
        keptPeek = Notifs.peek && !Notifs.peek.discard ? Notifs.peek : null;
        keptMoment = Moments.now || null;
    }
    function adopt() {
        armed = false;
        takeFile.reload();
        const id = takeFile.text().trim();
        takeId = /^[0-9]+$/.test(id) ? id : "";
        privateTake = privateTake || sensitiveFile.present();
        targetFile.reload();
        targetFile.text();
        pending = D.started(pending, takeId, Date.now());
    }
    function pressed(kind) {
        if (staged || !kind) return;
        const now = Date.now();
        const g = D.guess(kind, Activities.voxState, state, now - pressAt, now - lastTapAt);
        lastTapAt = kind === "release" && now - pressAt < D.TAP_MS ? now : 0;
        if (kind === "hold" || kind === "toggle" || kind === "command") {
            if (g === "recording" || kind === "hold") pressAt = now;
        }
        if (g === "") return;
        if (g === "idle") {
            if (doing) return;
            const e = { kind: "cancelled", at: Date.now(), take: takeId, chars: 0, limit: false, guess: true };
            pressGuess = g;
            ending = e;
            endHold.interval = D.holdFor(e.kind);
            endHold.restart();
        } else pressGuess = g;
        pressEnd.restart();
    }
    Timer { id: pressEnd; interval: D.PRESS_MS; onTriggered: root.pressGuess = "" }
    FileView {
        path: Paths.runtime + "/kuwai/vox-press"
        watchChanges: true
        blockLoading: true
        printErrors: false
        onFileChanged: { reload(); root.pressed(D.press(text())); }
        onLoadFailed: setText("")
    }
    function checkAlive() { if (!alive.running) alive.running = true; }
    Process {
        id: alive
        command: ["sh", "-c", 'p=$(cat "$1/pid" 2>/dev/null) && [ -n "$p" ] && kill -0 "$p" 2>/dev/null', "sh", root.dir]
        onExited: code => {
            if (code === 0 || !Activities.voxActive || root.staged) return;
            root.dead = true;
            root.died();
        }
    }
    Timer {
        interval: 10000; repeat: true
        running: Activities.voxActive && !root.staged && !root.dead
        onTriggered: root.checkAlive()
    }
    function died() {
        if (doing) { doing = null; doLiveEnd.stop(); }
        ending = D.stopped(Date.now());
        endHold.interval = D.holdFor(ending.kind);
        endHold.restart();
    }
    function show(e) {
        if (!e) return;
        lastAt = Math.max(lastAt, e.at);
        if (e.kind === "delivered" || e.kind === "clipboard") { finalFile.reload(); resultFile.reload(); timingFile.reload(); timingLate.restart(); }
        ending = e;
        endHold.interval = D.holdFor(e.kind, e);
        endHold.restart();
    }
    function gateWords() {
        if (wordsOpen || fieldTake || !Activities.voxText || !Activities.voxActive) return;
        const wait = D.wordsWaitFor(targetClass);
        if (wait <= 0) { wordsWait.stop(); wordsOpen = true; return; }
        wordsWait.interval = wait;
        if (!wordsWait.running) wordsWait.restart();
    }
    Timer {
        id: wordsWait
        onTriggered: {
            Activities.voxRecheckField();
            if (Activities.voxInField) root.fieldTake = true;
            else root.wordsOpen = Activities.voxActive;
        }
    }
    Timer {
        id: endGrace
        interval: Theme.handoffMs * 3
        onTriggered: {
            outcomeFile.reload();
            root.settle(outcomeFile.text());
            if (!root.ending && !root.doing && root.since > 0 && Activities.voxGoneAt >= root.since) root.died();
            root.closeIfDone();
        }
    }
    function settle(raw) {
        let rec = null;
        try { rec = JSON.parse(raw || "null"); } catch (e) { rec = null; }
        if (rec && rec.take_id) pending = D.finished(pending, rec.take_id);
        if (rec && rec.take_id && String(rec.take_id) === doTake) return;
        if (since <= 0) return;
        const cur = D.ending(rec, { id: takeId, since: since });
        const e = cur || (prevTake ? D.ending(rec, prevTake) : null);
        if (!e || e.at <= lastAt || (ending && (ending.at === e.at || (ending.guess && ending.kind === e.kind)))) return;
        if (queuedEnding && queuedEnding.at === e.at) return;
        if (doing || Activities.voxActive || !cur) { const q = D.later(e, false); if (q) queuedEnding = q; return; }
        if (asking && endHold.running) { queuedEnding = e; return; }
        show(e);
    }
    function settleDo(raw) {
        if (staged) return;
        let rec = null;
        try { rec = JSON.parse(raw || "null"); } catch (e) { rec = null; }
        const now = Date.now();
        const l = D.doLive(rec, now);
        if (l) {
            if (doing && doing.at === l.at) return;
            if (l.state === "wake") {
                if (Activities.voxActive || asking || Saver.locked) return;
                app = "";
                screen = Screens.focusedName || "";
                wordsOpen = false;
                level = VoxRing.quiet();
            }
            doing = l;
            doTake = l.take;
            if (l.cls) app = appFor(l.cls);
            ending = null;
            endHold.stop();
            doLiveEnd.interval = l.state === "wake" ? Math.max(1, l.at + D.DO_LIVE_MS.wake - now) : D.DO_LIVE_MS[l.state];
            doLiveEnd.restart();
            return;
        }
        const e = D.doEnding(rec, now);
        if (!e || (ending && ending.at === e.at)) return;
        if (Activities.voxActive && !doing) return;
        doing = null;
        doLiveEnd.stop();
        if (e.cls) app = appFor(e.cls);
        ending = e;
        endHold.interval = D.holdFor(e.kind, e);
        endHold.restart();
    }
    function doCall(args) {
        Quickshell.execDetached(["sh", "-c", 'command -v shuush >/dev/null 2>&1 && exec shuush do "$@"', "sh"].concat(args));
    }
    function confirm(n) { const a = D.answer(ending, n); if (a.length) doCall(a); }
    function dismiss() { const a = D.leave(ending); if (a.length) doCall(a); }
    function appFor(cls) {
        let entry = null;
        try { entry = cls ? DesktopEntries.heuristicLookup(cls) : null; } catch (e) { entry = null; }
        return D.appName(cls, entry && entry.name ? entry.name : "");
    }
    Timer {
        id: endHold
        onTriggered: {
            if (root.keepEnding()) return;
            root.ending = null;
            root.bringFailed = false;
            const q = root.queuedEnding;
            root.queuedEnding = null;
            if (q && !root.doing && !Activities.voxActive && Date.now() - q.at < D.PENDING_MS) root.show(q);
            root.closeIfDone();
        }
    }
    function keepEnding() {
        if (!after.length || Island.panel !== "dictation") return false;
        endHold.restart();
        return true;
    }
    Timer { id: doLiveEnd; onTriggered: { root.doing = null; root.closeIfDone(); } }
    function closeIfDone() { if (phase === "" && Island.panel === "dictation") { if (Island.history.length) Island.back(); else Island.close(); } }

    Timer {
        interval: 250; repeat: true; triggeredOnStart: true
        running: root.listening
        onTriggered: root.now = Date.now()
    }

    FileView { id: takeFile; path: root.dir + "/take_id"; blockLoading: true; blockAllReads: true; printErrors: false }
    FileView {
        id: outcomeFile
        blockAllReads: true
        path: root.dir + "/outcome.json"
        watchChanges: true
        blockLoading: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.settle(text())
    }
    FileView {
        path: root.dir + "/do.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.settleDo(text())
    }
    FileView {
        id: finalFile
        path: root.dir + "/pp_final"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            if (root.hidden || root.since <= 0) return;
            const t = D.finalText(text(), root.since);
            if (t) root.final = t;
        }
    }
    FileView {
        id: resultFile
        path: root.dir + "/pp_result"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.cleaned = D.cleanupResult(text())
        onLoadFailed: root.cleaned = null
    }
    FileView {
        id: timingFile
        path: root.endedTake ? root.dir + "/takes/" + root.endedTake + "/timing.json" : ""
        printErrors: false
        onLoaded: root.cleanMs = D.cleanupMs(text())
        onLoadFailed: root.cleanMs = -1
    }
    Timer { id: timingLate; interval: Theme.enterMs * 4; onTriggered: { resultFile.reload(); timingFile.reload(); } }
    FileView {
        id: sensitiveFile
        blockAllReads: true
        property bool here: false
        function present() { reload(); text(); return here; }
        path: root.dir + "/sensitive_field"
        watchChanges: true
        blockLoading: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { here = true; if (Activities.voxActive) root.privateTake = true; }
        onLoadFailed: here = false
    }
    FileView {
        path: root.takeId ? root.dir + "/takes/" + root.takeId + "/pp_private" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.privateTake = true
    }
    FileView {
        id: targetFile
        blockAllReads: true
        path: root.dir + "/target_window"
        blockLoading: true
        printErrors: false
        onLoaded: {
            let w = {};
            try { w = JSON.parse(text() || "{}") || {}; } catch (e) { w = {}; }
            root.targetClass = String(w.class || "");
            root.app = root.appFor(root.targetClass);
            const t = w.address ? Hyprland.toplevels.values.find(x => D.sameWindow(x.address, w.address)) : null;
            if (t && t.monitor && t.monitor.name) root.screen = t.monitor.name;
        }
        onLoadFailed: { root.app = ""; root.targetClass = ""; }
    }

    readonly property var pwSource: PwState.defaultSource
    function heardFrom(s) {
        const g = s ? PwState.linkGroups.find(l => l && l.target === s && l.source && !l.source.isStream) : null;
        return g ? g.source : pwSource;
    }
    readonly property var heard: listening ? heardFrom(Activities.voxStreams[0]) : null
    PwObjectTracker { objects: root.heard ? [root.heard] : [] }
    PwNodePeakMonitor {
        id: voice
        node: root.heard
        enabled: root.listening && !Saver.away
    }
    Timer {
        interval: 45; repeat: true
        running: voice.enabled
        onTriggered: {
            const p = voice.peak;
            const t = Date.now();
            root.level = VoxRing.listen(root.level, p, interval);
            if (p > D.SIGNAL) root.lastSignal = t;
            if (root.level.glow > D.SPEECH) root.lastSpeech = t;
            root.hist = D.ripple(root.hist, root.level.glow);
            root.bars = D.bars(root.hist);
        }
    }

    function open(screenName) { Island.openOn("dictation", screenName || screen || Screens.focusedName, "pointer", "island"); }
    function finish() { Activities.voxToggle(); }
    function cancel() {
        if (waking) {
            Quickshell.execDetached(["shuush", "wake", "--cancel", String(doing.at)]);
            doLiveEnd.stop();
            doing = null;
            closeIfDone();
            return;
        }
        Quickshell.execDetached(["sh", "-c", 's="$1/voxtype-cancel.sh"; [ -x "$s" ] && exec "$s" now; exec voxtype record cancel', "sh", Activities.scripts]);
    }
    function undoLast() { Quickshell.execDetached([Paths.bin + "/kuwai-clip", "undo-last"]); }
    function pasteLast() { Quickshell.execDetached([Paths.bin + "/kuwai-clip", "paste-last", "clean"]); }
    function bringBack() { if (!recover.running) recover.running = true; }
    Process {
        id: recover
        command: ["sh", "-c", "if command -v shuush >/dev/null 2>&1; then exec shuush recover; fi; exec voxtype record recover"]
        onExited: code => {
            if (code !== 0) { root.bringFailed = true; return; }
            if (root.phase !== "recovered") return;
            root.ending = null;
            endHold.stop();
            if (Island.panel === "dictation") { if (Island.history.length) Island.back(); else Island.close(); }
        }
    }
}
