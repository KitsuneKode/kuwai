import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "clipstate.mjs" as ClipState
import "recordSeat.mjs" as RecordSeat
import "reaperContract.mjs" as ReaperContract

Scope {
    id: root

    required property var clip
    property bool recordSetup: false
    property real kuwaiRecSince: 0
    property string kuwaiRecTarget: ""
    property string kuwaiRecPid: ""
    property var kuwaiMeta: null
    readonly property bool kuwaiMetaReady: kuwaiRecSince > 0 && !!kuwaiMeta && kuwaiMeta.takePid === kuwaiRecPid
    property bool reaperRecDirReady: false
    property real reaperRecSince: 0
    property string reaperRecTarget: ""
    property real reaperPendingSince: 0
    property string reaperPendingTarget: ""
    property string reaperRecPid: ""
    property var reaperPendingInfo: null
    property var reaperRecInfo: null
    property bool reaperBootRead: false
    property string reaperBootId: ""
    property bool reaperContractChecked: false
    property bool reaperContractOk: false
    property var reaperContractState: null
    property string reaperContractPid: ""
    property string reaperContractKey: ""
    property var reaperContractPending: null
    property bool reaperContractLive: false
    property bool reaperSavedPrimed: false
    property string reaperSavedKey: ""
    property var reaperLastSaved: null
    property real recSince: 0
    property string recTarget: ""
    readonly property bool reaperRecording: kuwaiRecSince <= 0 && reaperRecSince > 0
    readonly property var recInfo: reaperRecording && reaperRecInfo ? reaperRecInfo
        : root.kuwaiMetaReady ? Object.assign({}, kuwaiMeta, { since: recSince, target: recTarget })
        : ({ since: recSince, paused: false, pausedSince: 0, pausedTotalMs: 0, screens: [], mode: "", target: recTarget })
    readonly property bool recPaused: recInfo.paused === true
    readonly property bool recCanPause: reaperRecording || (kuwaiMetaReady && kuwaiMeta.canPause === true)
    readonly property var recScreens: recInfo.screens || []
    readonly property string recMode: recInfo.mode || ""
    readonly property bool recKeystrokes: recInfo.keystrokes === true
    function recSeconds(nowSec) { return ClipState.recordedSeconds(recInfo, nowSec); }
    property real recNow: Date.now() / 1000
    Timer { running: root.recSince > 0 && !root.recPaused && !root.recStopping; interval: 500; repeat: true; triggeredOnStart: true; onTriggered: root.recNow = Date.now() / 1000 }
    readonly property real recElapsed: recSince > 0 ? recSeconds(recPaused ? recInfo.pausedSince : recNow) : 0
    property var screenNames: Quickshell.screens.map(s => s.name)
    readonly property var recordedOn: recSince > 0 ? RecordSeat.recordedScreens(screenNames, recScreens, recInfo.target || recTarget) : []
    readonly property bool recKnown: recordedOn.length > 0 && recordedOn.length < screenNames.length
    readonly property bool recAnyFree: recordedOn.length < screenNames.length
    function recClock(secs) { return ClipState.recordClock(secs); }
    property real recSwitchedAt: 0
    property string recScreensKey: ""
    onRecScreensChanged: {
        const next = recScreens.slice();
        if (recSince > 0 && RecordSeat.switchedScreens(recScreensKey ? recScreensKey.split(",") : [], next)) recSwitchedAt = Date.now();
        recScreensKey = recSince > 0 ? next.join(",") : "";
    }
    function setPaused(want, reaper) {
        const cmd = !reaper ? [recBin, "pause", want ? "on" : "off", kuwaiRecPid]
            : reaperContractOk ? [reaperBin, want ? "pause" : "resume"]
            : RecordSeat.pauseArgs(want, Paths.runtime + "/reaper/recording.active", reaperBin);
        const p = pauseCommand.createObject(root, { command: cmd, pausing: want, reaper: !!reaper });
        p.running = true;
    }
    Component {
        id: pauseCommand
        Process {
            property bool pausing
            property bool reaper
            onExited: code => {
                if (code !== 0) {
                    const want = pausing, own = reaper;
                    Moments.failed({ key: "recording", label: want ? "Couldn’t pause recording" : "Couldn’t resume recording",
                                     still: want ? "It is still recording" : "It is still paused, and what you have is safe", icon: "record",
                                     act: ["Try again", () => root.setPaused(want, own)] });
                }
                destroy();
            }
        }
    }
    function recordError(label) {
        Moments.show({ kind: "error", glyph: "\u{f002c}", label: label, ring: -1, tone: Theme.textPrimary }, 2600);
    }
    function ambiguousRecording() {
        if (kuwaiRecSince <= 0 || reaperRecSince <= 0) return false;
        recordError("Two recordings active. Use each recorder's controls.");
        return true;
    }
    function manualPause(want) {
        if (recSince <= 0 || ambiguousRecording() || recStopping || (Saver.locked && !want)) return;
        if (!recCanPause) { recordError("This recording can't be paused"); return; }
        if (recPaused === want) return;
        recLockStep("manual");
        setPaused(want, reaperRecording);
    }
    function pauseRecording() { manualPause(true); }
    function resumeRecording() { manualPause(false); }
    function togglePause() { if (recPaused) resumeRecording(); else pauseRecording(); }
    property bool recLockPaused: false
    readonly property string recPausedLabel: RecordSeat.pausedLabel(recPaused, recLockPaused)
    function recLockStep(event) {
        const r = RecordSeat.lockStep({ lockPaused: recLockPaused, paused: recPaused, canPause: recCanPause, stopping: reaperRecording && recStopping }, event);
        recLockPaused = r.lockPaused;
        if (r.pause) setPaused(true, reaperRecording);
    }
    onRecPausedChanged: if (!recPaused) recLockStep("resumed")
    onRecSinceChanged: if (recSince <= 0) recLockStep("ended")
    readonly property bool nativeNeedsPause: Saver.locked && kuwaiMetaReady && !kuwaiMeta.paused
    readonly property bool reaperNeedsPause: Saver.locked && reaperRecSince > 0 && !!reaperRecInfo && !reaperRecInfo.paused && !recStopping
    onNativeNeedsPauseChanged: if (nativeNeedsPause) {
        if (recCanPause) recLockStep("lock");
        else recordError("Recording continues: pause unavailable");
    }
    onReaperNeedsPauseChanged: if (reaperNeedsPause) {
        if (reaperRecording) recLockStep("lock");
        else setPaused(true, true);
    }
    IpcHandler {
        target: "record"
        function pause(): void { root.pauseRecording(); }
        function resume(): void { root.resumeRecording(); }
        function stop(): void { if (root.recSince > 0) root.stopRecording(); }
        function state(): string {
            return JSON.stringify({ recording: root.recSince > 0, reaper: root.reaperRecording, paused: root.recPaused, lockPaused: root.recLockPaused, seconds: Math.floor(root.recElapsed),
                on: root.recordedOn, mode: root.recMode, switchedAt: root.recSwitchedAt, keystrokes: root.recKeystrokes, contract: root.reaperContractOk });
        }
    }
    function syncRecState() {
        recSince = kuwaiRecSince > 0 ? kuwaiRecSince : reaperRecSince;
        recTarget = kuwaiRecSince > 0 ? kuwaiRecTarget : reaperRecTarget;
    }
    function clearReaperRec() {
        reaperPendingSince = 0;
        reaperPendingTarget = "";
        reaperRecSince = 0;
        reaperRecTarget = "";
        reaperRecPid = "";
        reaperPendingInfo = null;
        reaperRecInfo = null;
        recStopping = false;
        syncRecState();
    }
    function forgetLegacyReaperPending() {
        reaperPendingSince = 0;
        reaperPendingTarget = "";
        reaperPendingInfo = null;
        reaperRecPid = "";
    }
    function clearReaperContract() {
        reaperContractState = null;
        reaperContractPid = "";
        reaperContractKey = "";
        reaperContractPending = null;
        reaperContractLive = false;
        clearReaperRec();
    }
    function showReaperContract(info) {
        reaperRecInfo = info;
        reaperRecSince = info.since;
        reaperRecTarget = info.target;
        recStopping = !!info.stopping;
        syncRecState();
    }
    function readReaperContract(raw) {
        const step = ReaperContract.contractStep(raw, { nowSec: Date.now() / 1000, bootId: reaperBootId, seenSaved: reaperSavedKey, primed: reaperSavedPrimed });
        reaperContractChecked = true;
        if (!step.authoritative) {
            if (!reaperContractOk) return;
            reaperContractOk = false;
            clearReaperContract();
            reaperRecView.reload();
            return;
        }
        if (!reaperContractOk) {
            reaperContractOk = true;
            forgetLegacyReaperPending();
        }
        reaperSavedKey = step.savedKey;
        reaperSavedPrimed = true;
        if (step.saved) {
            reaperLastSaved = step.saved;
            recStopping = false;
        }
        const rec = step.recording;
        if (!rec || !step.info) {
            if (reaperContractKey !== "" || reaperRecSince > 0) clearReaperContract();
            return;
        }
        const key = ReaperContract.recordingKey(rec);
        reaperContractState = { v: 1, recording: rec, lastSaved: null };
        reaperContractPending = step.info;
        if (reaperContractLive && key === reaperContractKey) { showReaperContract(step.info); return; }
        reaperContractLive = false;
        reaperContractKey = key;
        reaperContractPid = String(rec.pid);
        Qt.callLater(() => { if (root.reaperContractPid) reaperContractAlive.reload(); });
    }
    function checkReaperContractAlive(stat) {
        if (!reaperContractOk || !reaperContractState) return;
        const ticks = ReaperContract.statStartTicks(stat);
        const pid = reaperContractPid;
        const live = ReaperContract.isReaperRecordingLive(reaperContractState,
            { bootId: reaperBootId, startTicksForPid: p => String(p) === pid ? ticks : null });
        if (!live) { clearReaperContract(); return; }
        if (!reaperContractLive) {
            reaperContractLive = true;
            if (reaperContractPending) showReaperContract(reaperContractPending);
        }
    }
    property bool recStopping: false
    Timer { id: stoppingGiveUp; interval: 15000; onTriggered: root.recStopping = false }
    property var recSaved: null
    readonly property string recBin: Paths.bin + "/kuwai-rec"
    readonly property string reaperBin: Paths.bin + "/kuwai-reaper"
    readonly property string recState: Paths.stateHome + "/kuwai/recording"
    function recordKey() {
        if (recStopping) return;
        if (recSince > 0) { stopRecording(); return; }
        if (!recordSetup) { clip.open = false; clip.screen = Screens.screenNamed(Screens.focusedName); }
        recordSetup = !recordSetup;
    }
    function startRecording(source, audio, fps, preset) {
        recordSetup = false;
        recCmd.command = [recBin, "start", source, audio, String(fps), preset || "sharp"];
        recStartLater.restart();
    }
    function stopRecording() {
        if (ambiguousRecording() || recStopping || recSince <= 0) return;
        if (reaperRecording) {
            recStopping = true;
            stoppingGiveUp.restart();
            Apps.run([reaperBin, "stop"]);
            return;
        }
        recCmd.command = [recBin, "stop"];
        recCmd.running = true;
    }
    Timer { id: recStartLater; interval: 260; onTriggered: recCmd.running = true }
    Process { id: recCmd }
    TickListener { every: "fiveSeconds"; running: root.kuwaiRecSince > 0; onTriggered: { if (!recCheck.running) recCheck.running = true; } }
    Process { id: recCheck; command: [root.recBin, "status"] }
    FileView {
        path: root.kuwaiRecSince > 0 ? root.recState + ".meta.json" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try { root.kuwaiMeta = JSON.parse(text()); }
            catch (e) { root.kuwaiMeta = null; }
        }
        onLoadFailed: root.kuwaiMeta = null
    }
    FileView {
        path: root.recState
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const raw = text().trim(), f = raw.includes("\t") ? raw.split("\t") : raw.split(/\s+/);
            const since = Number(f[1]), valid = f.length >= 4 && Number.isFinite(since) && since > 0;
            root.kuwaiRecPid = valid ? f[0] : "";
            root.kuwaiRecSince = valid ? since : 0;
            root.kuwaiRecTarget = valid ? f[3] : "";
            root.recSince = root.kuwaiRecSince > 0 ? root.kuwaiRecSince : (root.reaperRecSince || 0);
            root.recTarget = root.kuwaiRecSince > 0 ? root.kuwaiRecTarget : (root.reaperRecTarget || "");
        }
        onLoadFailed: { root.kuwaiRecSince = 0; root.kuwaiRecTarget = ""; root.syncRecState(); }
    }
    property string hostStarted: ""
    property var controlScreens: ({})
    readonly property bool hostControls: Object.keys(controlScreens).some(k => controlScreens[k])
    property string hostUiText: ""
    function reportControls(screen, can) {
        if (!screen || (controlScreens[screen] === true) === can) return;
        const next = Object.assign({}, controlScreens);
        if (can) next[screen] = true; else delete next[screen];
        controlScreens = next;
    }
    onHostControlsChanged: Qt.callLater(writeHostUi)
    onHostStartedChanged: Qt.callLater(writeHostUi)
    function writeHostUi() {
        if (!reaperRecDirReady) return;
        const t = "kuwai " + Quickshell.processId + "\nstarted " + hostStarted + "\ncontrols " + (hostControls ? 1 : 0) + "\n";
        if (t === hostUiText) return;
        hostUiText = t;
        hostUi.setText(t);
    }
    Process {
        running: true
        command: ["sh", "-c", "mkdir -p \"$1\" && sed 's/.*) //' /proc/$PPID/stat | cut -d' ' -f20", "sh", Paths.runtime + "/reaper"]
        stdout: StdioCollector { onStreamFinished: root.hostStarted = /^[0-9]+$/.test(text.trim()) ? text.trim() : "" }
        onExited: {
            root.reaperRecDirReady = true;
            Qt.callLater(root.writeHostUi);
        }
    }
    FileView {
        id: hostUi
        path: root.reaperRecDirReady ? Paths.runtime + "/reaper/host-ui" : ""
        atomicWrites: true
        printErrors: false
    }
    FileView {
        path: "/proc/sys/kernel/random/boot_id"
        printErrors: false
        onLoaded: { root.reaperBootId = ReaperContract.bootIdOf(text()); root.reaperBootRead = true; }
        onLoadFailed: root.reaperBootRead = true
    }
    FileView {
        id: reaperStateView
        path: root.reaperRecDirReady && root.reaperBootRead ? Paths.runtime + "/reaper/state.json" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.readReaperContract(text())
        onLoadFailed: root.readReaperContract("")
    }
    FileView {
        id: reaperContractAlive
        path: root.reaperContractPid ? "/proc/" + root.reaperContractPid + "/stat" : ""
        printErrors: false
        onLoaded: root.checkReaperContractAlive(text())
        onLoadFailed: { if (root.reaperContractOk) root.clearReaperContract(); }
    }
    TickListener {
        every: "fiveSeconds"
        running: root.reaperContractLive && root.reaperContractPid !== ""
        onTriggered: reaperContractAlive.reload()
    }
    FileView {
        path: root.reaperRecDirReady ? Paths.runtime + "/reaper/recording.saved" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: { if (!root.reaperContractOk) root.recStopping = false; }
    }
    FileView {
        id: reaperRecView
        path: root.reaperRecDirReady && root.reaperContractChecked ? Paths.runtime + "/reaper/recording.active" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            if (root.reaperContractOk) return;
            const r = ClipState.parseReaperRecording(text(), Date.now() / 1000);
            if (!r.active) { root.clearReaperRec(); return; }
            if (r.pid && r.pid === root.reaperRecPid && root.reaperRecSince > 0) {
                root.reaperRecInfo = r;
                root.reaperRecSince = r.since;
                root.reaperRecTarget = r.target;
                root.recStopping = !!r.stopping;
                root.syncRecState();
                return;
            }
            if (r.pid) {
                root.reaperPendingInfo = r;
                root.reaperPendingSince = r.since;
                root.reaperPendingTarget = r.target;
                root.reaperRecPid = r.pid;
                Qt.callLater(() => { if (root.reaperRecPid) reaperRecAlive.reload(); });
                return;
            }
            root.reaperPendingSince = 0;
            root.reaperPendingTarget = "";
            root.reaperRecPid = "";
            root.reaperPendingInfo = null;
            root.reaperRecInfo = r;
            root.reaperRecSince = r.since;
            root.reaperRecTarget = r.target;
            root.recStopping = !!r.stopping;
            root.syncRecState();
        }
        onLoadFailed: { if (!root.reaperContractOk) root.clearReaperRec(); }
    }
    FileView {
        id: reaperRecAlive
        path: root.reaperRecPid ? "/proc/" + root.reaperRecPid + "/cmdline" : ""
        printErrors: false
        onLoaded: {
            if (root.reaperContractOk) return;
            if (!ClipState.reaperCmdlineAlive(text())) { root.clearReaperRec(); return; }
            if (root.reaperPendingSince > 0) {
                root.reaperRecInfo = root.reaperPendingInfo;
                root.reaperPendingInfo = null;
                root.reaperRecSince = root.reaperPendingSince;
                root.reaperRecTarget = root.reaperPendingTarget;
                root.reaperPendingSince = 0;
                root.reaperPendingTarget = "";
                root.recStopping = !!(root.reaperRecInfo && root.reaperRecInfo.stopping);
                root.syncRecState();
            }
        }
        onLoadFailed: { if (!root.reaperContractOk) root.clearReaperRec(); }
    }
    TickListener {
        every: "fiveSeconds"
        running: !root.reaperContractOk && root.reaperRecSince > 0 && root.reaperRecPid !== ""
        onTriggered: reaperRecAlive.reload()
    }
    FileView {
        path: root.recState + "-saved"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const raw = text().trim(), f = raw.includes("\t") ? raw.split("\t") : raw.split(/\s+/);
            const at = Number(f[0]), duration = Number(f[1]), age = Date.now() / 1000 - at;
            if (f.length >= 3 && Number.isFinite(at) && Number.isFinite(duration) && duration >= 0 && age >= 0 && age < 8) {
                root.recSaved = { at, duration, path: f[2], thumb: f[3] || "" };
                savedClear.restart();
            } else root.recSaved = null;
        }
    }
    Timer { id: savedClear; interval: 5000; onTriggered: root.recSaved = null }
}
