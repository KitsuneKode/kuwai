pragma Singleton

// Clipboard history for the Super+V panel (modules/clipboard).
//
// History is cliphist's: kuwai-clipboard.service's two wl-paste watchers
// store every copy, text and images (no HyDE needed). kuwai adds what cliphist doesn't keep: when each
// entry was copied (a wl-paste watcher of our own stamps new ones), and
// pins, saved as files of their own so they outlive the 750-entry cap.
// bin/kuwai-clip does the decoding, pasting and opening.
//
// Search is fzf's: letters in order, scored for runs and word starts, with
// its extended syntax: 'exact  ^prefix  suffix$  !not.
//
// Nothing that looks like a secret (API keys, tokens, private keys, JWTs,
// long random strings) is shown in full until asked; see `secret`.
// (This header has no braces: Quickshell's scanner stops at the first one.)

import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.config
import Quickshell.Io
// Quickshell reloads on QML changes, not on the JS modules they import: after
// changing clipstate.mjs, save a QML file too (or restart).
import "clipstate.mjs" as ClipState
import "caches.mjs" as Caches
import "recordSeat.mjs" as RecordSeat
import "reaperContract.mjs" as ReaperContract

Singleton {
    id: root

    property bool open: false

    // ── Screen recording (bin/kuwai-rec), shown by the island ─────────────
    // recordSetup: the island's setup panel (source, audio, frame rate).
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
    property real recSince: 0                  // epoch seconds while recording, else 0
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
        const p = pauseCommand.createObject(root, { command: cmd, pausing: want });
        p.running = true;
    }
    Component {
        id: pauseCommand
        Process {
            property bool pausing
            onExited: code => {
                if (code !== 0) root.recordError(pausing ? "Couldn't pause recording" : "Couldn't resume recording");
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
    property var recSaved: null                // { at, duration, path, thumb } just after a stop
    readonly property string recBin: Paths.bin + "/kuwai-rec"
    readonly property string reaperBin: Paths.bin + "/kuwai-reaper"
    readonly property string recState: Paths.stateHome + "/kuwai/recording"
    function recordKey() {
        if (recStopping) return;
        if (recSince > 0) { stopRecording(); return; }
        if (!recordSetup) { open = false; screen = Screens.screenNamed(Screens.focusedName); }
        recordSetup = !recordSetup;
    }
    function startRecording(source, audio, fps, preset) {
        recordSetup = false;
        recCmd.command = [recBin, "start", source, audio, String(fps), preset || "sharp"];
        recStartLater.restart();                 // let the island fold away first (a region pick follows)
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
    // A crashed recorder cannot update its state file; check only while recording.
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
    property var screen: null
    property string startFilter: "all"

    property var items: []          // history, newest first: entry objects (see parse), without held deletes
    property var raw: []            // the same as cliphist lists it, held deletes included
    function setRaw(list) { raw = list; items = ClipState.visible(list, holds); pruneCaches(); }
    property var pins: []           // pinned entries, newest pin first
    readonly property var previewRefs: new Set(raw.concat(pins).map(e => ref(e)))
    property var previewOwners: ({})
    property bool previewReady: false
    onPreviewRefsChanged: if (previewReady) syncPreviews()

    function retainPreviewRefs(table) {
        const keys = Object.keys(table);
        if (keys.every(key => previewRefs.has(key))) return table;
        const kept = {};
        for (const key of keys) if (previewRefs.has(key)) kept[key] = table[key];
        return kept;
    }
    function syncPreviews() {
        previewOwners = retainPreviewRefs(previewOwners);
        for (const key of previewRefs) if (!previewOwners[key]) previewOwners[key] = {};
        thumbs = retainPreviewRefs(thumbs);
        thumbRetryAt = retainPreviewRefs(thumbRetryAt);
        pending = retainPreviewRefs(pending);
        renders = retainPreviewRefs(renders);
        fileInfo = retainPreviewRefs(fileInfo);
    }
    property var times: ({})        // cliphist id → when it was copied (ms)
    property bool loaded: false
    property var dictationItems: []
    property string dictationState: "loading"
    readonly property bool dictationBusy: dictationCommand.running
    signal dictationActionDone(string action, bool ok)
    property var shotItems: []
    property string shotState: "loading"
    readonly property bool shotBusy: shotCommand.running
    signal shotActionDone(string action, bool ok, string detail)

    readonly property string bin: Paths.bin + "/kuwai-clip"
    readonly property string dataDir: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/kuwai-data/clipboard"
    readonly property string stateFile: Paths.stateHome + "/kuwai/clipboard.json"
    readonly property string thumbDir: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/kuwai/clip/thumbs"

    // A window that opens while the shelf holds the keyboard (Satty after a
    // screenshot, a dialog, an app you launched) must get it: the shelf steps aside.
    Connections {
        target: typeof Hyprland !== "undefined" ? Hyprland : null
        function onRawEvent(event) {
            if (event.name !== "openwindow" || !(root.open || root.recordSetup)) return;
            root.open = false; root.recordSetup = false;
            Island.giveFocus(String(event.data || "").split(",")[0]);   // Satty from Quick Look, an app from Open
        }
    }
    function toggle(filter) {
        if (open && (!filter || filter === startFilter)) { open = false; return; }
        startFilter = filter || "all";
        refresh();
        target = { cls: "", title: "" };
        targetProbe.running = true;
        // Open at once where the shell thinks you are (a key pressed right after
        // must find the panel); Hyprland's answer moves it if that lagged behind.
        const seq = ++openSeq;
        root.screen = Screens.focused;
        root.open = true;
        Screens.refresh(n => { if (seq === root.openSeq && root.open) root.screen = Screens.screenNamed(n); });
    }
    property int openSeq: 0

    // Where ↵ will paste: the window that had focus when the panel opened.
    property var target: ({ cls: "", title: "" })
    Process {
        id: targetProbe
        command: ["hyprctl", "activewindow", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { const w = JSON.parse(text); root.target = { cls: w.class || "", title: w.title || "", address: w.address || "" }; }
                catch (e) { root.target = { cls: "", title: "" }; }
                const p = root.pendingPaste;
                root.pendingPaste = null;
                if (p) root.pasteTo(p.args, p.input);
            }
        }
    }
    function targetName() {
        const c = target.cls || "";
        if (!c) return "";
        const known = { "kitty": "Kitty", "com.mitchellh.ghostty": "Ghostty", "zen": "Zen", "zen-browser": "Zen", "firefox": "Firefox", "google-chrome": "Chrome", "brave-browser": "Brave", "code": "VS Code", "code-oss": "VS Code", "cursor": "Cursor", "t3 code": "T3 Code", "t3code": "T3 Code", "obsidian": "Obsidian", "discord": "Discord", "vesktop": "Discord", "org.gnome.nautilus": "Files" };
        const k = c.toLowerCase();
        return known[k] || (c.split(".").pop().charAt(0).toUpperCase() + c.split(".").pop().slice(1));
    }

    // ── Reading ──────────────────────────────────────────────────────────
    function refresh() { if (!lister.running) lister.running = true; }
    function refreshDictation() {
        if (!dictationLister.running) dictationLister.running = true;
    }
    function refreshShots() {
        if (!shotLister.running) shotLister.running = true;
    }
    function renameShot(path) {
        if (shotCommand.running || !path) return;
        shotCommand.action = "rename";
        shotCommand.command = [Paths.bin + "/kuwai-shots-index", "rename", path];
        shotCommand.running = true;
    }
    function annotateShot(path) {
        if (!path) return;
        open = false;
        Apps.run(["sh", "-c", 'if rb=$("$1" --which 2>/dev/null); then exec "$rb" annotate "$2"; fi; exec xdg-open "$2"', "annotate", Paths.bin + "/kuwai-reaper", path]);
    }
    function copyShotFile(path) {
        if (!path) return;
        open = false;
        run(["copy-file", path]);
    }
    Process {
        id: shotLister
        command: [Paths.bin + "/kuwai-shots-index", "list", "--limit", "60", "--full-ocr"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.shotItems = JSON.parse(text).map(item =>
                        Object.assign({ id: item.path, pin: "", kind: "image", shot: true, ext: item.name.split(".").pop() || "png", dims: "", preview: item.title || item.name, secret: false }, item));
                    root.shotState = "ready";
                } catch (err) {
                    root.shotItems = [];
                    root.shotState = "unavailable";
                }
            }
        }
    }
    Process {
        id: shotCommand
        property string action: ""
        property string outText: ""
        stdout: StdioCollector { onStreamFinished: shotCommand.outText = text }
        onExited: code => {
            let detail = "";
            try { const d = JSON.parse(outText); detail = d.new ? d.new.split("/").pop() : ""; } catch (e) {}
            outText = "";
            root.shotActionDone(action, code === 0, detail);
            root.refreshShots();
        }
    }
    function dictationAction(action, id) {
        if (dictationCommand.running) return;
        dictationCommand.command = id ? [bin, "dictation", action, id] : [bin, "dictation", action];
        dictationCommand.running = true;
    }
    Process {
        id: dictationLister
        command: [root.bin, "dictation", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.dictationItems = JSON.parse(text).map(item =>
                        Object.assign({ pin: "", kind: "text", dictation: true, secret: root.looksSecret(item.preview) }, item));
                    root.dictationState = "ready";
                } catch (err) {
                    root.dictationItems = [];
                    root.dictationState = "unavailable";
                }
            }
        }
    }
    Process {
        id: dictationCommand
        onExited: code => {
            root.dictationActionDone(command[2], code === 0);
            root.refreshDictation();
        }
    }
    Process {
        id: lister
        command: [root.bin, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = [];
                for (const line of text.split("\n")) {
                    const tab = line.indexOf("\t");
                    if (tab < 1) continue;
                    out.push(root.parse(line.slice(0, tab), line.slice(tab + 1)));
                }
                root.stampNew(out);
                root.holds = ClipState.prune(root.holds, out);
                root.setRaw(out);
                root.loaded = true;
            }
        }
    }

    // An entry from its cliphist preview:
    //   kind     image | file | link | color | path | email | code | text
    //   secret   looks like a credential (shown masked)
    function parse(id, preview, extra) {
        const e = Object.assign({ id: id, preview: preview, pin: "", kind: "text", ext: "", size: "", dims: "", secret: false }, extra || {});
        const img = preview.match(/^\[\[ binary data (\S+ \S+) (png|jpeg|jpg|gif|webp|bmp|svg\+xml|tiff|x-icon)(?: (\d+x\d+))? \]\]$/);
        if (img) {
            e.kind = "image";
            e.size = img[1];
            e.ext = img[2] === "jpeg" ? "jpg" : img[2] === "svg+xml" ? "svg" : img[2];
            e.dims = img[3] || "";
            return e;
        }
        if (/^\[\[ binary data/.test(preview)) { e.kind = "file"; return e; }
        const t = preview.trim();
        // Copied files: a list of file:// URIs (what a file manager puts on
        // the clipboard). They paste back as files (kuwai-clip copy).
        if (/^file:\/\//.test(t)) { e.kind = "files"; return e; }
        if (/^(https?|ftp):\/\/\S+$/i.test(t)) e.kind = "link";
        else if (/^mailto:\S+$|^[\w.+-]+@[\w-]+\.[\w.-]+$/.test(t)) e.kind = "email";
        else if (/^(#([0-9a-f]{3,4}|[0-9a-f]{6}|[0-9a-f]{8})|rgba?\([\d\s.,%]+\)|hsla?\([\d\s.,%deg]+\))$/i.test(t)) e.kind = "color";
        else if (/^(file:\/\/|~\/|\/)[^\s]*$/.test(t)) e.kind = "path";
        else if (/[{};]\s|=>|\bfunction\b|\bconst\b|\bimport\b|\bdef\b|\breturn\b|^\s*(\$|#!)|<\/?\w+>/.test(t)) e.kind = "code";
        e.secret = looksSecret(t) || (id !== "" && !!root.secretIds[id]);
        return e;
    }

    // ── Secrets ──────────────────────────────────────────────────────────
    function entropy(s) {
        const n = {};
        for (const c of s) n[c] = (n[c] || 0) + 1;
        let h = 0;
        for (const c in n) { const p = n[c] / s.length; h -= p * Math.log2(p); }
        return h;
    }
    function looksSecret(t) {
        if (/\b(sk-(ant-|proj-)?[A-Za-z0-9_-]{20,}|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|glpat-[A-Za-z0-9_-]{20,}|xox[abpr]-[A-Za-z0-9-]{10,}|AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{35}|npm_[A-Za-z0-9]{30,}|hf_[A-Za-z0-9]{30,})\b/.test(t)) return true;
        if (/eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\./.test(t)) return true;
        if (/-----BEGIN [A-Z ]*PRIVATE KEY-----/.test(t)) return true;
        // One long random-looking word: mixed classes, high entropy, no path or URL shape.
        if (/^\S{24,200}$/.test(t) && !/^(https?:|file:|\/|~)/.test(t)
            && /[a-z]/.test(t) && /[A-Z]/.test(t) && /\d/.test(t) && entropy(t) > 4.0) return true;
        return false;
    }

    // ── When things were copied ──────────────────────────────────────────
    // wl-paste prints a line on every clipboard change; the next list says
    // which id that was. Entries from before the shell started have no time.
    // A copy appends a line to times.tsv (kuwai-clip stamp): that's our cue
    // to re-read the list (no clipboard watcher of the shell's own: one per
    // reload was being left behind).
    Timer { id: stampSoon; interval: 400; onTriggered: root.refresh() }
    property bool firstList: true
    signal copied(var entry)
    property real copiedAt: 0
    // Copy times live in times.tsv ("id<TAB>ms" lines), written by
    // `kuwai-clip stamp` from its own wl-paste watcher at the moment of every
    // copy, whether or not this shell is running. Re-copying something moves
    // it to the top under the same id; its latest time wins.
    property bool primed: false
    property string lastTop: ""
    function stampNew(list) {
        if (!primed) {
            primed = true;
            lastTop = list.length ? list[0].id : "";
        } else if (list.length && list[0].id !== lastTop) {
            lastTop = list[0].id;
            copiedAt = Date.now();
            copied(list[0]);
            if (list[0].secret) expireSoon(list[0].id);
        } else if (!list.length) {
            lastTop = "";
        }
        if (!list.length) return;
        // Secrets already in the history (from before a restart, or copied
        // while the shell was down) get their deadline too: from when they
        // were copied (times.tsv outlives the shell), else from now.
        for (const e of list)
            if (e.secret && !isPinned(e)) expireSoon(e.id, times[e.id]);
        // A marked id no longer in the history (deleted, cleared) is forgotten.
        const live = {};
        for (const e of list) live[e.id] = true;
        const gone = Object.keys(secretIds).filter(k => !live[k]);
        if (gone.length) {
            const s = Object.assign({}, secretIds);
            for (const k of gone) delete s[k];
            secretIds = s;
            saveState();
        }
    }
    FileView {
        path: root.dataDir + "/times.tsv"
        watchChanges: true
        printErrors: false
        onFileChanged: { reload(); stampSoon.restart(); }
        onLoaded: {
            const t = {};
            for (const line of text().split("\n")) {
                const tab = line.indexOf("\t");
                if (tab > 0) t[line.slice(0, tab)] = Number(line.slice(tab + 1));
            }
            root.times = t;
        }
    }

    // ── Secrets leave history after a minute ─────────────────────────────
    // Password managers mark their copies (x-kde-passwordManagerHint), and
    // cliphist never stores those. What it can't know: an API key, a token,
    // a private key you copied by hand (looksSecret). Those stay long enough
    // to paste, then leave the history (not the clipboard itself, and never
    // a pin: pinning one is saying "keep it").
    readonly property int secretSecs: 60
    // Entries that are secrets because of where they came from (a code copied
    // from a notification), which the text alone wouldn't show after a
    // restart: their ids, kept in the state file with the pins. The deadline
    // is still from when it was copied (times.tsv), so a restart neither
    // forgets a code nor gives it a fresh minute (review 2026-11-10, finding 11).
    property var secretIds: ({})
    function forgetSecret(id) {
        if (!secretIds[id]) return;
        const s = Object.assign({}, secretIds);
        delete s[id];
        secretIds = s;
        saveState();
    }
    property var expiring: []                 // [{ id, at }]
    function expireSoon(id, copiedMs) {
        if (expiring.some(x => x.id === id)) return;
        const from = copiedMs > 0 ? Math.min(copiedMs, Date.now()) : Date.now();
        expiring = [...expiring, { id: id, at: from + secretSecs * 1000 }];
    }
    Timer {
        interval: 5000; repeat: true
        running: root.expiring.length > 0
        onTriggered: {
            const now = Date.now();
            const due = root.expiring.filter(x => x.at <= now);
            if (!due.length) return;
            root.expiring = root.expiring.filter(x => x.at > now);
            for (const x of due) {
                const e = root.raw.find(i => i.id === x.id);
                if (e && root.isPinned(e)) continue;
                root.setRaw(root.raw.filter(i => i.id !== x.id));
                root.run(["delete", x.id]);
                root.forgetSecret(x.id);
            }
        }
    }

    // ── Pins ─────────────────────────────────────────────────────────────
    function isPinned(e) { return e.pin !== "" || pins.some(p => p.source === e.id && e.id !== ""); }
    function pinOf(e) { return e.pin !== "" ? pins.find(p => p.pin === e.pin) : pins.find(p => p.source === e.id); }
    function togglePin(e) {
        const p = pinOf(e);
        if (p) {
            run(["unpin", p.pin]);
            pins = pins.filter(x => x !== p);
            saveState();
            return;
        }
        const proc = pinner.createObject(root, { entry: e });
        proc.running = true;
    }
    Component {
        id: pinner
        Process {
            id: pinProc
            property var entry
            command: [root.bin, "pin", entry.id]
            stdout: StdioCollector {
                onStreamFinished: {
                    const file = text.trim();
                    if (!file) return;
                    const e = pinProc.entry;
                    root.pins = [Object.assign({}, e, { pin: file, source: e.id, pinnedAt: Date.now(), time: root.times[e.id] || 0 }), ...root.pins];
                    root.saveState();
                }
            }
            onExited: destroy(1000)
        }
    }

    // ── Actions ──────────────────────────────────────────────────────────
    function ref(e) { return e.pin !== "" ? "pin:" + e.pin : e.id; }
    property var pendingPaste: null
    function pasteTo(args, input) {
        if (targetProbe.running) { pendingPaste = { args: args, input: input }; return; }
        run(args.concat([target.cls || "", target.address || ""]), input);
    }
    function paste(e) { open = false; pasteTo(["paste", ref(e)]); }
    function pasteDictation(e, field) { open = false; pasteTo(["paste-dictation", e.id, field]); }
    function copy(e) { open = false; run(["copy", ref(e)]); }
    function openWith(e) {
        open = false;
        const h = e.kind === "link" ? linkHandler(e.preview.trim()) : null;
        if (h) Apps.run(h.command);
        else run(["open", ref(e)]);
    }
    function editIn(e) { open = false; run(["edit", ref(e)]); }

    // ── Links go to the app that's best at them ──────────────────────────
    // Apple Music → Cider, YouTube Music → its app, Discord → Vesktop, Zoom
    // → the meeting, a media file → mpv; anything else the default browser.
    // Only apps that are installed are used (probed once at start).
    property var apps: ({})
    Process {
        running: true
        command: ["sh", "-c", "for a in cider youtube-music vesktop zoom mpv obsidian; do command -v $a >/dev/null && echo $a; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const a = {};
                for (const n of text.split("\n")) if (n) a[n] = true;
                root.apps = a;
            }
        }
    }
    function linkHandler(url) {
        let u;
        try { u = new URL(url); } catch (err) { return null; }
        const host = u.hostname.replace(/^www\./, "");
        if (host === "music.apple.com" && apps.cider)
            return { name: "Cider", glyph: "\u{f0388}", command: ["xdg-open", "itmss://" + host + u.pathname + u.search] };
        if (host === "music.youtube.com" && apps["youtube-music"])
            return { name: "YouTube Music", glyph: "\u{f05c3}", command: ["youtube-music", url] };
        if ((host === "discord.com" || host === "discord.gg" || host === "canary.discord.com") && apps.vesktop)
            return { name: "Vesktop", glyph: "\u{f066f}", command: ["vesktop", url] };
        const zoom = host.endsWith("zoom.us") && u.pathname.match(/^\/j\/(\d+)/);
        if (zoom && apps.zoom)
            return { name: "Zoom", glyph: "\u{f0567}", command: ["xdg-open", "zoommtg://zoom.us/join?confno=" + zoom[1] + (u.searchParams.get("pwd") ? "&pwd=" + u.searchParams.get("pwd") : "")] };
        if (/\.(mp4|mkv|webm|mov|m3u8|mp3|flac|ogg|opus)(\?|$)/i.test(u.pathname) && apps.mpv)
            return { name: "mpv", glyph: "\u{f0567}", command: ["mpv", "--force-window=immediate", url] };
        return null;
    }
    // What "open" will do with this entry, in words.
    function openLabel(e) {
        if (!e) return "Open";
        if (e.kind === "link") {
            const h = linkHandler(e.preview.trim());
            if (h) return "Open in " + h.name;
            const host = e.preview.trim().replace(/^\w+:\/\//, "").split("/")[0].replace(/^www\./, "");
            return /(^|\.)youtube\.com$|youtu\.be$/.test(host) ? "Watch in browser" : "Open in browser";
        }
        return e.kind === "image" ? "Open in image viewer" : e.kind === "path" ? "Open the file" : "Open with default app";
    }
    // ── Deleting, with a way back (⌃Z for Theme.undoMs) ───────────────────
    // cliphist can't put a copy back where it was, so a delete is held: the
    // entry is hidden (a pin leaves the pin list, its place remembered) and
    // deleted for real when the window ends, when the panel closes, or, after
    // a restart in between, at the next start (the held ids are in the state
    // file). The bookkeeping is services/clipstate.mjs (tests/shell).
    property var holds: ClipState.empty()
    readonly property bool canUndo: holds.batches.length > 0
    // Hold a delete of these entries; returns how many it holds.
    function hold(entries) {
        const h = ClipState.hold(holds, entries, pins, Date.now(), Theme.undoMs);
        if (h === holds) return 0;
        const b = h.batches[h.batches.length - 1];
        holds = h;
        if (b.pins.length) pins = ClipState.withoutPins(pins, b);
        items = ClipState.visible(raw, holds);
        saveState();
        holdWindow.restart();
        return b.ids.length + b.pins.length;
    }
    // Bring the latest delete back; returns its cards' keys ("i:id", "p:pin"),
    // or null when there's nothing left to undo (or the window has ended).
    function undo() {
        const r = ClipState.undo(holds, Date.now());
        if (!r.batch) return null;
        holds = r.holds;
        if (r.batch.pins.length) pins = ClipState.withPins(pins, r.batch);
        items = ClipState.visible(raw, holds);
        saveState();
        if (!holds.batches.length) holdWindow.stop();
        return ClipState.keysOf(r.batch);
    }
    // The window ends: what's held is deleted for real, secrets included.
    function commitHeld() {
        holdWindow.stop();
        if (!holds.batches.length) return;
        const c = ClipState.commit(holds);
        holds = c.holds;
        purge(c.ids, c.pins);
    }
    Timer { id: holdWindow; interval: Theme.undoMs; onTriggered: root.commitHeld() }
    onOpenChanged: if (!open) commitHeld()
    function purge(ids, pinFiles) {
        // The copy on top going isn't a new copy: no "Copied" pill for the one under it.
        if (ids.indexOf(lastTop) >= 0) lastTop = "";
        expiring = expiring.filter(x => ids.indexOf(x.id) < 0);
        for (const id of ids) { forgetSecret(id); run(["delete", id]); }
        for (const p of pinFiles) run(["unpin", p]);
        // Invalidate the preview owner immediately while the delete runs.
        // Otherwise the old card can reappear and a pending reply can refill it.
        setRaw(raw.filter(entry => !ids.includes(entry.id)));
        saveState();
    }
    function wipe() { commitHeld(); setRaw([]); run(["wipe"]); }
    // Edited or transformed text: copy it, or paste it where you were.
    function copyText(t) { open = false; run(["copy-text", "-"], t); }
    function pasteText(t) { open = false; pasteTo(["paste-text", "-"], t); }
    // Copied files, checked each time they're shown (moved? deleted?):
    // cb([{ path, name, exists, dir, type, size, pages, preview }]).
    property var fileInfo: ({})
    function files(e, cb) {
        const r = ref(e), owner = previewOwners[r];
        if (!owner) return;
        const request = {};
        owner.fileRequest = request;
        capture(["files", r], out => {
            if (root.previewOwners[r] !== owner || owner.fileRequest !== request) return;
            let d = [];
            try { d = JSON.parse(out); } catch (err) {}
            root.fileInfo = Object.assign({}, root.fileInfo, { [r]: d });
            if (cb) cb(d);
        });
    }

    // Rich rendering of text (markdown, highlighted code, mermaid), cached
    // per entry: cb({ kind, lang, html, image }). A render goes when its entry
    // leaves the history (deleted, expired, past cliphist's cap), and at most
    // renderCap are kept (the newest entries'): Caches.pruneKeyed.
    property var renders: ({})
    readonly property int renderCap: 100
    function render(e, cb) {
        const r = ref(e), owner = previewOwners[r];
        if (renders[r]) { cb(renders[r]); return; }
        capture(["render", r], out => {
            if (!owner || root.previewOwners[r] !== owner) return;
            let d = { kind: "text" };
            try { d = JSON.parse(out); } catch (err) {}
            root.renders[r] = d;
            if (Object.keys(root.renders).length > root.renderCap) root.pruneCaches();
            cb(d);
        });
    }
    // What's cached per entry (renders, decoded images, file details) only for
    // entries still in the history or pinned. Held deletes count as there (⌃Z).
    function liveRefs() {
        const live = raw.map(e => e.id);
        for (const p of pins) live.push("pin:" + p.pin);
        return live;
    }
    readonly property bool away: Saver.sessionAway
    onAwayChanged: if (away && !open) coolCaches()
    function coolCaches() {
        let dropped = false;
        if (Object.keys(renders).length > 0) { renders = ({}); dropped = true; }
        if (Object.keys(fileInfo).length > 0) { fileInfo = ({}); dropped = true; }
        if (thumbs && Object.keys(thumbs).length > 0) { thumbs = ({}); dropped = true; }
        if (typeof thumbRetryAt !== "undefined" && thumbRetryAt && Object.keys(thumbRetryAt).length > 0) { thumbRetryAt = ({}); dropped = true; }
        if (shotItems.length > 0) { shotItems = []; shotState = "loading"; dropped = true; }
        if (dictationItems.length > 0) { dictationItems = []; dictationState = "loading"; dropped = true; }
        if (dropped && typeof gc === "function" && typeof Qt !== "undefined") Qt.callLater(gc);
    }
    Timer {
        id: cacheCool
        interval: Theme.panelForgetMs
        running: !root.open && (Object.keys(root.renders).length > 0 || Object.keys(root.fileInfo).length > 0 || Object.keys(root.thumbs).length > 0 || root.shotItems.length > 0 || root.dictationItems.length > 0)
        onTriggered: root.coolCaches()
    }
    function pruneCaches() {
        const live = liveRefs();
        renders = Caches.pruneKeyed(renders, live, renderCap);
        const t = Caches.pruneKeyed(thumbs, live, live.length);
        if (t !== thumbs) thumbs = t;
        pending = Caches.pruneKeyed(pending, live, live.length);
        const f = Caches.pruneKeyed(fileInfo, live, live.length);
        if (f !== fileInfo) fileInfo = f;
    }
    onPinsChanged: pruneCaches()
    // Text out of an image; an image saved as a file. cb(output).
    function ocr(e, cb) {
        if (e.shot) captureCommand([Paths.bin + "/kuwai-ocr", e.path], cb);
        else capture(["ocr", ref(e)], cb);
    }
    property string liveTextBin: ""
    property bool liveTextProbed: false
    function probeLiveText() {
        if (liveTextProbed) return;
        liveTextProbed = true;
        liveTextProbe.running = true;
    }
    function liveText(path) {
        if (!liveTextBin || !path) return;
        Apps.run([liveTextBin, "--ocr-select", path]);
    }
    Process {
        id: liveTextProbe
        command: ["sh", "-c", 'p=$(command -v reaper-overlay) && grep -qaF -- --ocr-select "$p" && printf %s "$p"']
        stdout: StdioCollector {
            onStreamFinished: root.liveTextBin = text.startsWith("/") ? text.trim() : ""
        }
    }
    function save(e, cb) { capture(["save", ref(e)], cb); }
    function capture(args, cb) { captureCommand([root.bin, ...args], cb); }
    function captureCommand(command, cb) {
        const p = capturer.createObject(root, { command: command, done: cb });
        p.running = true;
    }
    Component {
        id: capturer
        Process {
            id: cap
            property var done
            stdout: StdioCollector { onStreamFinished: if (cap.done) cap.done(text.trim()) }
            onExited: destroy(1000)
        }
    }
    // Forget everything that looks like a secret, in one go.
    function forgetSecrets() {
        const s = raw.filter(e => e.secret);
        setRaw(raw.filter(e => !e.secret));
        for (const e of s) run(["delete", e.id]);
    }

    function run(args, input) {
        const piped = input !== undefined && input !== null;
        const p = runner.createObject(root, { command: [root.bin, ...args], input: piped ? String(input) : "", stdinEnabled: piped });
        p.running = true;
    }
    Component {
        id: runner
        Process {
            property string input
            onStarted: if (stdinEnabled) { write(input); input = ""; stdinEnabled = false; }
            onExited: code => {
                if (command[1] === "copy-temporary") {
                    if (code !== 0 && code !== 124) root.recordError("Couldn't copy privately");
                    destroy();
                    return;
                }
                if (code === 3 && command[1] && command[1].startsWith("paste"))
                    Moments.show({ kind: "copied", glyph: "\u{f018f}", label: "Copied", value: "Its window has gone: paste it where you like", ring: -1, tone: Theme.textPrimary }, 2600);
                if (code === 5 && command[1] && command[1].startsWith("paste"))
                    Moments.show({ kind: "copied", glyph: "\u{f018f}", label: "Copied", value: "Couldn’t paste here: press paste yourself", ring: -1, tone: Theme.textPrimary }, 2600);
                if (code === 4 && command[1] === "paste-dictation")
                    Moments.show({ kind: "error", glyph: "\u{f002c}", label: "Couldn’t paste dictation", ring: -1, tone: Theme.textPrimary }, 2600);
                destroy();
                root.refresh();
            }
        }
    }

    // Images: decoded into the cache once, on demand, for the rows on screen.
    property var thumbs: ({})       // ref → file path
    property var pending: ({})
    property var thumbRetryAt: ({})
    function beginThumb(key, make) {
        if (!previewOwners[key] || pending[key] || (thumbRetryAt[key] || 0) > Date.now()) return null;
        const proc = make();
        if (proc) pending[key] = proc;
        return proc;
    }
    function finishThumb(key, proc, path) {
        if (pending[key] !== proc) return false;
        delete pending[key];
        if (path) {
            delete thumbRetryAt[key];
            const next = Object.assign({}, thumbs, { [key]: "file://" + path });
            const keys = Object.keys(next);
            while (keys.length > 60) delete next[keys.shift()];
            thumbs = next;
        } else thumbRetryAt[key] = Date.now() + Theme.panelPollMs;
        return true;
    }
    function thumb(e) {
        if (!e || e.kind !== "image") return "";
        const r = ref(e);
        if (thumbs[r]) return thumbs[r];
        if (e.pin !== "") return "file://" + dataDir + "/pins/" + e.pin;
        const p = beginThumb(r, () => thumber.createObject(root, { key: r, command: [root.bin, "thumb", e.id, e.ext || "png"] }));
        if (p) p.running = true;
        return "";
    }
    Component {
        id: thumber
        Process {
            id: thumbProc
            property string key
            stdout: StdioCollector {
                onStreamFinished: {
                    const path = text.trim();
                    if (path) root.finishThumb(thumbProc.key, thumbProc, path);
                }
            }
            onExited: {
                root.finishThumb(thumbProc.key, thumbProc, "");
                destroy();
            }
        }
    }

    // Full text of one entry, for the preview.
    signal textReady(string ref, string text)
    function fetchText(e) {
        if (e.kind === "image" || e.kind === "file") return;
        const p = texter.createObject(root, { key: ref(e), command: [root.bin, "text", ref(e)] });
        p.running = true;
    }
    Component {
        id: texter
        Process {
            id: textProc
            property string key
            stdout: StdioCollector { onStreamFinished: root.textReady(textProc.key, text) }
            onExited: destroy(1000)
        }
    }

    // ── State on disk: copy times and pins ───────────────────────────────
    FileView {
        id: state
        path: root.stateFile
        printErrors: false
        onLoadFailed: root.stateLoaded = true          // no file yet: nothing to lose by writing one
        onLoaded: {
            root.stateLoaded = true;
            try {
                const d = JSON.parse(text());
                root.secretIds = (d.secrets && typeof d.secrets === "object") ? d.secrets : ({});
                root.pins = (d.pins || []).map(p => Object.assign(root.parse("", p.preview || "", { pin: p.pin, source: p.source || "" }), { pinnedAt: p.pinnedAt || 0, time: p.time || 0 }));
                // The history may have been read first: mark (and start the
                // deadline of) what the saved ids say is a secret.
                root.setRaw(root.raw.map(e => root.secretIds[e.id] && !e.secret ? Object.assign({}, e, { secret: true }) : e));
                for (const e of root.raw)
                    if (root.secretIds[e.id] && !root.isPinned(e)) root.expireSoon(e.id, root.times[e.id]);
                // Deletes still held when the shell last stopped: purged now, never shown again.
                const left = ClipState.fromState(d.held);
                if (left.ids.length || left.pins.length) {
                    root.pins = root.pins.filter(p => left.pins.indexOf(p.pin) < 0);
                    root.holds = ClipState.markGone(root.holds, left.ids);
                    root.setRaw(root.raw);
                    Qt.callLater(() => root.purge(left.ids, left.pins));   // not from inside the file's own load
                }
            } catch (e) {}
        }
    }
    // Never before the file was read: a save then would write empty pins over yours.
    property bool stateLoaded: false
    function saveState() {
        if (!stateLoaded) return;
        state.setText(JSON.stringify({
            pins: pins.map(p => ({ pin: p.pin, source: p.source, preview: p.preview, pinnedAt: p.pinnedAt, time: p.time })),
            secrets: secretIds,
            held: ClipState.toState(holds)
        }));
    }
    Component.onCompleted: { previewReady = true; syncPreviews(); refresh(); }

    // ── fzf-style matching ───────────────────────────────────────────────
    // Terms are ANDed. A term is fuzzy (letters in order) unless marked:
    // 'exact  ^prefix  suffix$  !negated. Smart case: an uppercase letter
    // makes the term case-sensitive. Returns { score, pos } or null.
    function terms(q) {
        return q.split(/\s+/).filter(t => t).map(t => {
            const o = { neg: false, mode: "fuzzy", text: t };
            if (o.text.startsWith("!")) { o.neg = true; o.text = o.text.slice(1); o.mode = "exact"; }
            if (o.text.startsWith("'")) { o.mode = "exact"; o.text = o.text.slice(1); }
            if (o.text.startsWith("^")) { o.mode = "prefix"; o.text = o.text.slice(1); }
            if (o.text.endsWith("$") && o.text.length > 1) { o.mode = o.mode === "prefix" ? "equal" : "suffix"; o.text = o.text.slice(0, -1); }
            o.cased = /[A-Z]/.test(o.text);
            return o;
        }).filter(o => o.text);
    }
    function isBoundary(c) { return c === undefined || /[\s\/\\_\-.:,;()\[\]{}"'@#=+|]/.test(c); }
    function fuzzy(needle, hay) {
        // Forward: does it match at all, and where does it end?
        let i = 0, end = -1;
        for (let j = 0; j < hay.length && i < needle.length; j++) if (hay[j] === needle[i]) { i++; if (i === needle.length) end = j; }
        if (end < 0) return null;
        // Backward from the end: the tightest window (fzf v1).
        let start = end;
        for (let k = needle.length - 1, j = end; j >= 0; j--) if (hay[j] === needle[k]) { start = j; if (--k < 0) break; }
        // Score that window: 16 a letter, word starts +8 (first letter ×2),
        // runs +4 a step, gaps −1 a skipped char.
        const pos = [];
        let score = 0, run = 0, prev = -2;
        for (let k = 0, j = start; j <= end && k < needle.length; j++) {
            if (hay[j] !== needle[k]) continue;
            let s = 16;
            const atWord = isBoundary(hay[j - 1]) || (hay[j - 1] && /[a-z]/.test(hay[j - 1]) && /[A-Z]/.test(hay[j]));
            if (atWord) s += k === 0 ? 16 : 8;
            run = j === prev + 1 ? run + 1 : 0;
            s += run * 4;
            if (prev >= 0) s -= Math.min(8, j - prev - 1);
            score += s;
            pos.push(j);
            prev = j;
            k++;
        }
        return { score: score - Math.min(16, start) * 0.25, pos: pos };
    }
    function match(ts, text) {
        if (!ts.length) return { score: 0, pos: [] };
        const lower = text.toLowerCase();
        let score = 0, pos = [];
        for (const t of ts) {
            const hay = t.cased ? text : lower;
            const needle = t.cased ? t.text : t.text.toLowerCase();
            let m = null;
            if (t.mode === "fuzzy") m = fuzzy(needle, hay);
            else {
                const at = t.mode === "prefix" ? (hay.startsWith(needle) ? 0 : -1)
                         : t.mode === "suffix" ? (hay.endsWith(needle) ? hay.length - needle.length : -1)
                         : t.mode === "equal" ? (hay === needle ? 0 : -1)
                         : hay.indexOf(needle);
                if (at >= 0) m = { score: needle.length * 20 + (isBoundary(hay[at - 1]) ? 16 : 0), pos: [...Array(needle.length).keys()].map(x => x + at) };
            }
            if (t.neg) { if (m) return null; continue; }
            if (!m) return null;
            score += m.score;
            pos = pos.concat(m.pos);
        }
        return { score: score, pos: pos };
    }
    // Text with matched characters marked (StyledText), escaped.
    function marked(text, pos, color) {
        const esc = c => c === "&" ? "&amp;" : c === "<" ? "&lt;" : c === ">" ? "&gt;" : c;
        if (!pos || !pos.length) return [...text].map(esc).join("");
        const set = new Set(pos);
        let out = "", open = false;
        for (let i = 0; i < text.length; i++) {
            const on = set.has(i);
            if (on && !open) { out += `<font color="${color}"><b>`; open = true; }
            if (!on && open) { out += "</b></font>"; open = false; }
            out += esc(text[i]);
        }
        return out + (open ? "</b></font>" : "");
    }
}
