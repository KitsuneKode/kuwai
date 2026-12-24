pragma Singleton

// Idle: the ladder of docs/IDLE.md (dim, fade, lock, then the screensaver
// over the lock and the screens off; sleep), owned by the shell.
// idleLadder.mjs says when each step comes; this file runs them. A step held
// never fires. Only presentation mode suppresses automatic locking for Caffeine.
//
// Before any sleep the screen locks first (kuwai-sleepguard), and
// `loginctl lock-session` locks too. If the shell can't run, kuwai-shell
// starts hypridle as the fallback (bin/kuwai-shell: broken()).
// (No braces before the pragma: Quickshell's scanner stops at the first.)

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import qs.config
import "idleLadder.mjs" as Ladder
import "idleRules.mjs" as Rules
import "screentime.mjs" as ST
import "fullscreenState.mjs" as FilmState

Singleton {
    id: root

    // Preference is not readiness. Keep protection until the replacement acknowledges.
    property string confirmedOwner: "shell"
    property string ownerError: ""
    property string attemptOwner: ""
    readonly property bool enabled: root.confirmedOwner !== "hypridle"
    function reconcileOwner() {
        if (Settings.idleOwner !== "hypridle") root.confirmedOwner = "shell";
        if (ownerCommand.running || ownerCheck.running) return;
        root.attemptOwner = Settings.idleOwner === "hypridle" ? "hypridle" : "shell";
        ownerCommand.command = ["timeout", "10", "systemctl", "--user", root.attemptOwner === "hypridle" ? "start" : "stop", "hypridle.service"];
        ownerCommand.running = true;
    }
    function ownerStarted(code) {
        if (root.attemptOwner !== (Settings.idleOwner === "hypridle" ? "hypridle" : "shell")) { reconcileOwner(); return; }
        if (code !== 0) {
            root.ownerError = "hypridle didn't take over, so kuwai still dims and locks. Pick it again to hand over.";
            root.confirmedOwner = "shell";
            return;
        }
        if (root.attemptOwner === "hypridle") ownerCheck.running = true;
        else root.ownerError = "";
    }
    function ownerChecked(code) {
        if (Settings.idleOwner !== "hypridle") { root.confirmedOwner = "shell"; reconcileOwner(); return; }
        if (code === 0) { root.confirmedOwner = "hypridle"; root.ownerError = ""; }
        else { root.confirmedOwner = "shell"; root.ownerError = "hypridle isn't running, so kuwai still dims and locks. Start it, then pick it again."; }
    }
    Process { id: ownerCommand; onExited: (code, status) => root.ownerStarted(code) }
    Process {
        id: ownerCheck
        command: ["timeout", "10", "systemctl", "--user", "is-active", "--quiet", "hypridle.service"]
        onExited: (code, status) => root.ownerChecked(code)
    }
    Connections { target: Settings; function onIdleOwnerChanged() { root.reconcileOwner(); } }
    Component.onCompleted: {
        Qt.callLater(root.reconcileOwner);
        Qt.callLater(root.syncScreenTime);
    }
    Timer {
        interval: 5000; repeat: true; running: Settings.idleOwner === "hypridle"
        onTriggered: {
            if (ownerCommand.running || ownerCheck.running) return;
            if (root.confirmedOwner === "hypridle") ownerCheck.running = true;
            else root.reconcileOwner();
        }
    }
    readonly property bool battery: UPower.onBattery
    readonly property bool dictating: Activities.voxBusy && dictationLive
    readonly property var shownWorkspaces: Hyprland.monitors.values.filter(m => m.activeWorkspace).map(m => m.activeWorkspace.id)
    readonly property var fullscreenSpaces: Hyprland.workspaces.values.filter(w => w.hasFullscreen
        && Hyprland.monitors.values.some(m => m.activeWorkspace === w) && FilmState.workspaceHasTrueFullscreen(w, Hyprland.toplevels.values)).map(w => ({ id: w.id, hasFullscreen: true }))
    readonly property bool rulesOn: Settings.idleAllowApps.length > 0 || Settings.idleDenyApps.length > 0
    function windowsNow() {
        return Hyprland.toplevels.values.filter(t => t && t.workspace).map(t => {
            const o = t.lastIpcObject || {};
            return {
                cls: String((t.wayland && t.wayland.appId) || o.class || o.initialClass || ""),
                workspace: t.workspace.id,
                fullscreen: !!(t.wayland && t.wayland.fullscreen) || Number(o.fullscreen) >= 2
            };
        });
    }
    readonly property var ruleWindows: rulesOn || fullscreenSpaces.length > 0 ? windowsNow() : []
    readonly property var fullscreenHold: Rules.fullscreenHold({ workspaces: fullscreenSpaces, shown: shownWorkspaces, windows: ruleWindows, deny: Settings.idleDenyApps })
    readonly property bool fullscreen: fullscreenHold.held
    readonly property var fullscreenApps: fullscreenHold.apps
    readonly property var allowApps: Rules.allowActive(ruleWindows, shownWorkspaces, Settings.idleAllowApps)
    readonly property bool allowHeld: allowApps.length > 0
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "fullscreen" || event.name === "workspace" || event.name === "workspacev2"
                || event.name === "closewindow" || event.name === "movewindow" || event.name === "movewindowv2"
                || event.name === "destroyworkspace")
                Hyprland.refreshWorkspaces();
        }
    }
    readonly property bool inCall: Activities.micHoldsIdle || Activities.camInUse
    readonly property bool sharing: PwState.nodes.some(n => n && /^(xdph|xdg-desktop-portal-hyprland$)/.test(String(n.name || "")))
    readonly property string shareSaid: !PwState.settled ? "" : sharing ? "true" : "false"
    onShareSaidChanged: if (shareSaid !== "") Hyprland.dispatch("kuwai.share_stream(" + shareSaid + ", " + Quickshell.processId + ")")
    readonly property bool watching: inCall || sharing || stWatching !== ""
    readonly property bool stayAwake: Platform.omarchy && Omarchy.stayAwake
    readonly property bool awake: GameSession.playing || dictating || fullscreen || inCall || sharing || appHeld || allowHeld || (Platform.omarchy && Omarchy.stayAwake)
    readonly property bool held: Caffeine.on || awake
    readonly property var steps: Ladder.ladder({
        battery: battery,
        dim: battery ? Settings.idleDimBattery : Settings.idleDimAc,
        off: !Settings.idlePowerOff ? 0 : battery ? Settings.idleOffBattery : Settings.idleOffAc,
        lock: battery ? Settings.idleLockBattery : Settings.idleLockAc,
        sleep: battery ? Settings.idleSleepBattery : Settings.idleSleepAc,
        saverMins: Settings.screensaverMins,
        saverWhen: Settings.screensaverWhen,
        saverBattery: Settings.screensaverBattery,
        lockSaverMins: Settings.lockSaverMins,
        caffeine: Caffeine.on,
        presentation: Caffeine.presenting,
        holdsUnlocked: Caffeine.holdsUnlocked,
        displays: Caffeine.displays,
        working: Caffeine.working,
        awake: awake,
        watching: watching,
        awakeLock: Settings.idleAwakeLockMins * 60
    })
    readonly property int dimAfter: steps.dim
    readonly property int lockAfter: steps.lock
    readonly property int offAfter: steps.off
    readonly property int sleepAfter: steps.sleep
    readonly property int saverAfter: enabled ? steps.saver : 0
    readonly property bool saverAllowed: saverAfter > 0
    readonly property string saverLook: steps.look
    readonly property string saverAfterText: Ladder.afterText(saverAfter > 0 ? saverAfter : Math.max(1, Settings.screensaverMins) * 60)
    readonly property var saverLong: Ladder.longIdle(Settings.screensaverLongMins, steps.saver, steps.lock || steps.lockAnyway, steps.off)
    readonly property int lockDimAfter: Ladder.lockDimAt(steps.lockSaver, steps.lockedOff, Settings.screensaverLongMins)
    readonly property string lockSaverText: Ladder.afterText(steps.lockSaver)
    readonly property string lockedOffText: Ladder.afterText(steps.lockedOff)
    readonly property int saverLongAfter: saverLong.action === "clock" ? saverLong.at : 0
    readonly property string saverLongText: Ladder.afterText(saverLong.at)
    readonly property string awakeLockText: Ladder.afterText(Settings.idleAwakeLockMins * 60)
    property bool dictationLive: true
    Process {
        id: dictationCheck
        command: [Paths.bin + "/kuwai-dictating"]
        onExited: (code, status) => root.dictationLive = code === 0
    }
    Timer {
        interval: 30000; repeat: true; triggeredOnStart: true
        running: Activities.voxBusy
        onRunningChanged: if (running) root.dictationLive = true
        onTriggered: dictationCheck.running = true
    }
    property var appHolds: []
    readonly property var effectiveAppHolds: Rules.filterHolds(appHolds, Settings.idleDenyApps)
    readonly property bool appHeld: effectiveAppHolds.length > 0
    readonly property var holdLines: Rules.holdLines({
        caffeine: Caffeine.on,
        caffeineEnds: Caffeine.endsText,
        holds: effectiveAppHolds,
        allowApps: allowApps,
        fullscreen: fullscreen,
        fullscreenApps: fullscreenApps,
        mic: Activities.micHoldsIdle,
        cam: Activities.camInUse,
        sharing: sharing,
        dictating: dictating,
        stayAwake: stayAwake
    })
    readonly property bool musicHeld: Settings.idleNoSleepWhilePlaying && Media.playing && steps.sleep > 0
    readonly property string nextText: Rules.nextStep({ enabled: enabled, held: held || screensHeld || musicHeld || Caffeine.working,
        steps: Object.assign({}, steps, { off: screensHeld ? 0 : steps.off, sleep: musicHeld ? 0 : steps.sleep }) })
    readonly property string summary: {
        if (!enabled) return "External idle timers are in control"
        const parts = [battery ? "On battery" : "On power"]
        if (steps.dim) parts.push("Dim after " + Ladder.afterText(steps.dim))
        else if (Caffeine.displays) parts.push("Caffeine keeps displays on")
        if (steps.lock || steps.lockAnyway) parts.push("Lock after " + Ladder.afterText(steps.lock || steps.lockAnyway))
        else if (Caffeine.holdsUnlocked) parts.push("Lock paused " + Caffeine.endsText)
        if (screensHeld) parts.push("Screens held for work")
        else if (steps.lockedOff && (steps.lock || steps.lockAnyway)) parts.push("Screens off " + lockedOffText + " after lock")
        else if (steps.off) parts.push("Screens off after " + Ladder.afterText(steps.off))
        else if (!Settings.idlePowerOff) parts.push("Screen off disabled")
        if (Caffeine.working) parts.push(Caffeine.why)
        else if (musicHeld) parts.push("Sleep paused for music")
        else if (Caffeine.on) parts.push("Sleep paused")
        else if (steps.sleep) parts.push("Sleep after " + Ladder.afterText(steps.sleep))
        return parts.join(" · ")
    }
    readonly property var ruleKeys: ["idleAllowApps", "idleDenyApps"]
    readonly property int ruleLength: Rules.ruleLength
    function ruleHints() {
        return Rules.suggestions({ windows: windowsNow(), shown: shownWorkspaces, holds: appHolds, allow: Settings.idleAllowApps, deny: Settings.idleDenyApps });
    }
    function addRule(key, text) {
        if (!ruleKeys.includes(key)) return false;
        const next = Rules.addRule(Settings.value(key), text);
        return next !== null && Settings.set(key, next);
    }
    function removeRule(key, name) {
        if (ruleKeys.includes(key)) Settings.set(key, Rules.removeRule(Settings.value(key), name));
    }
    Process {
        id: inhibitBridge
        running: true
        command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-inhibit"]
        stdout: SplitParser {
            onRead: line => {
                let v = null;
                try { v = JSON.parse(line); } catch (e) { return; }
                if (Array.isArray(v)) root.appHolds = v;
            }
        }
        onExited: code => { root.appHolds = []; if (code !== 3 && code !== 4) bridgeAgain.start(); }
    }
    Timer { id: bridgeAgain; interval: 30000; onTriggered: inhibitBridge.running = true }
    readonly property string kuwai: Paths.bin + "/kuwai"

    function run(cmd) { Quickshell.execDetached(["sh", "-c", cmd]); }

    IdleStep {
        wanted: root.enabled && root.steps.dim > 0
        after: root.steps.dim
        respectInhibitors: true
        property bool down: false
        onIsIdleChanged: {
            if (isIdle && enabled) { down = true; Dim.down(); root.run("brightnessctl -sqd rgb:kbd_backlight set 0 2>/dev/null"); }
            else if (down) { down = false; Dim.up(); root.run("brightnessctl -qrd rgb:kbd_backlight 2>/dev/null"); }
        }
        onEnabledChanged: if (!enabled && down) { down = false; Dim.up(); root.run("brightnessctl -qrd rgb:kbd_backlight 2>/dev/null"); }
    }
    function lockNow() { if (!Saver.locked) Quickshell.execDetached([root.kuwai, "lock"]); }
    IdleStep {
        id: lockWarn
        wanted: root.enabled && root.steps.lock > 0
        after: root.steps.fade || root.steps.lock
        respectInhibitors: true
        onIsIdleChanged: root.syncWarning()
        onEnabledChanged: root.syncWarning()
    }
    IdleStep {
        id: anywayWarn
        wanted: root.enabled && root.steps.lockAnyway > 0
        after: root.steps.anywayFade || root.steps.lockAnyway
        respectInhibitors: false
        onIsIdleChanged: root.syncWarning()
        onEnabledChanged: root.syncWarning()
    }
    readonly property bool warnNormal: lockWarn.isIdle && lockWarn.wanted
    readonly property bool warnAnyway: anywayWarn.isIdle && anywayWarn.wanted
    readonly property bool warning: !Saver.locked && (warnNormal || warnAnyway)
    property bool fading: false
    function syncWarning() {
        if (!warning) { fading = false; lockSoon.stop(); return; }
        if (lockSoon.running) return;
        const lead = warnNormal ? (steps.fade > 0 ? steps.lock - steps.fade : 0)
            : (steps.anywayFade > 0 ? steps.lockAnyway - steps.anywayFade : 0);
        if (lead <= 0) { root.lockNow(); return; }
        fading = true;
        lockSoon.interval = lead * 1000;
        lockSoon.restart();
    }
    onWarningChanged: syncWarning()
    Timer { id: lockSoon; onTriggered: { if (root.warning) root.lockNow(); } }
    readonly property bool screensHeld: Settings.idleScreensWhileWork && Caffeine.workNow.length > 0
    property string dpmsPending: ""
    function screens(off) {
        const action = off ? "disable" : "enable";
        if (dpmsProc.running) { dpmsPending = action; return; }
        dpmsProc.command = ["hyprctl", "dispatch", 'hl.dsp.dpms({ action = "' + action + '" })'];
        dpmsProc.running = true;
    }
    Process {
        id: dpmsProc
        onExited: {
            Saver.probeDpms();
            if (root.dpmsPending !== "") {
                const next = root.dpmsPending;
                root.dpmsPending = "";
                dpmsProc.command = ["hyprctl", "dispatch", 'hl.dsp.dpms({ action = "' + next + '" })'];
                dpmsProc.running = true;
            }
        }
    }
    IdleStep {
        id: offMonitor
        wanted: root.enabled && root.steps.off > 0
        after: root.steps.off
        respectInhibitors: true
        onIsIdleChanged: root.syncScreens()
        onEnabledChanged: root.syncScreens()
    }
    IdleStep {
        id: lockRest
        wanted: root.enabled && Saver.locked && root.steps.lockSaver > 0
        after: root.steps.lockSaver
        respectInhibitors: false
        onIsIdleChanged: if (!isIdle && wanted && !Saver.screensOff) restHold.woke(); else if (!isIdle) restHold.release()
        onWantedChanged: if (!wanted) restHold.release()
    }
    MediaHold { id: restHold }
    function restTouched() { restHold.release(); }
    readonly property bool lockResting: (lockRest.isIdle || restHold.up) && lockRest.wanted && !Saver.screensOff
    IdleStep {
        id: lockDimStep
        wanted: root.enabled && Saver.locked && root.lockDimAfter > 0
        after: root.lockDimAfter
        respectInhibitors: false
        property bool down: false
        onIsIdleChanged: {
            if (isIdle && enabled) { down = true; Dim.down("lock"); }
            else if (down) { down = false; Dim.up("lock"); }
        }
        onEnabledChanged: if (!enabled && down) { down = false; Dim.up("lock"); }
    }
    readonly property bool lockDimming: lockDimStep.isIdle && lockDimStep.wanted && !Saver.screensOff
    IdleStep {
        id: lockedOff
        wanted: root.enabled && Saver.locked && root.steps.lockedOff > 0
        after: root.steps.lockedOff
        respectInhibitors: false
        onIsIdleChanged: root.syncScreens()
        onEnabledChanged: root.syncScreens()
    }
    property bool darkAsked: false
    property bool darkDone: false
    function darken() {
        if (!Saver.locked) return;
        darkAsked = true;
        darkLate.restart();
    }
    function lighten() {
        darkLate.stop();
        if (!darkAsked) return;
        const off = darkDone;
        darkAsked = false;
        darkDone = false;
        if (off && !screensWanted) screens(false);
    }
    IdleStep {
        wanted: root.darkAsked
        after: 1
        respectInhibitors: false
        onIsIdleChanged: {
            if (isIdle && wanted) { root.darkDone = true; root.screens(true); }
            else if (root.darkDone) root.lighten();
        }
    }
    Timer { id: darkLate; interval: 8000; onTriggered: if (!root.darkDone) root.lighten() }
    Connections { target: Saver; function onLockedChanged() { root.syncScreens(); root.syncWarning(); if (!Saver.locked) root.lighten(); } }
    readonly property bool screensWanted: !screensHeld
        && ((offMonitor.isIdle && offMonitor.wanted) || (lockedOff.isIdle && lockedOff.wanted))
    property bool screensDone: false
    function syncScreens() {
        const step = Ladder.screensStep(screensWanted, screensDone);
        if (step === "off") { screensDone = true; screens(true); }
        else if (step === "on") { screensDone = false; screens(false); }
    }
    onScreensHeldChanged: syncScreens()
    function wakeForCaffeine() {
        if (!Caffeine.holdsUnlocked || Saver.locked) return;
        if (Dim.wanted) Dim.up();
        syncWarning();
        if (screensDone || Saver.screensOff) { screensDone = false; screens(false); }
    }
    Connections { target: Caffeine; function onHoldsUnlockedChanged() { if (Caffeine.holdsUnlocked) Qt.callLater(root.wakeForCaffeine); } }
    IdleStep {
        id: sleepIdle
        wanted: root.enabled && !Caffeine.working && root.steps.sleep > 0
        after: root.steps.sleep
        respectInhibitors: true
        onIsIdleChanged: root.sleepIfIdle()
    }
    function sleepIfIdle() {
        if (sleepIdle.enabled && sleepIdle.isIdle && !(Settings.idleNoSleepWhilePlaying && Media.playing))
            Quickshell.execDetached([root.kuwai, "sleep", "--idle"]);
    }
    Connections { target: Media; function onPlayingChanged() { if (Media.playing) afterMusic.stop(); else afterMusic.restart(); } }
    Timer { id: afterMusic; interval: 10000; onTriggered: root.sleepIfIdle() }
    onEnabledChanged: { sleepGuard.running = enabled && !guardUnit; lockSignal.running = enabled; }

    // ── Lock before every sleep, and on `loginctl lock-session` ─────────
    // kuwai-sleepguard.service holds sleep until a lock is confirmed, outside
    // the shell; the shell runs the guard itself only where that unit can't start.
    property bool guardUnit: false
    Process {
        id: guardStart
        Component.onCompleted: running = true
        command: ["systemctl", "--user", "start", "kuwai-sleepguard.service"]
        onExited: (code, status) => { root.guardUnit = code === 0; sleepGuard.running = root.enabled && !root.guardUnit; }
    }
    Process {
        id: sleepGuard
        command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-sleepguard", root.kuwai]
        onExited: if (root.enabled && !root.guardUnit) rearm.restart()
    }
    Timer { id: rearm; interval: 500; onTriggered: if (root.enabled && !root.guardUnit) sleepGuard.running = true }
    Process {
        id: lockSignal
        Component.onCompleted: running = root.enabled
        command: ["setpriv", "--pdeathsig", "KILL", "--", "sh", "-c", 'setpriv --pdeathsig KILL -- gdbus monitor --system --dest org.freedesktop.login1 | grep --line-buffered -E "Session\\.Lock \\(\\)"']
        stdout: SplitParser { onRead: Quickshell.execDetached([root.kuwai, "lock"]) }
        onExited: if (root.enabled) relisten.restart()
    }
    Timer { id: relisten; interval: 3000; onTriggered: if (root.enabled) lockSignal.running = true }

    IdleStep {
        id: screenTimeQuiet
        wanted: true
        after: ST.QUIET_PROBE_S
        respectInhibitors: false
        onIsIdleChanged: {
            root.stQuietSince = isIdle ? Date.now() - timeout * 1000 : 0;
            root.syncScreenTime();
        }
    }
    IdleMonitor {
        id: screenTimeIdle
        timeout: ST.ATTENTION_GRACE_S
        respectInhibitors: false
        onIsIdleChanged: root.syncScreenTime()
    }
    property real stQuietSince: 0
    property real stHeldUntil: 0
    readonly property bool stCounting: inCall || stWatching !== ""
    onStCountingChanged: if (!stCounting) stHeldUntil = Date.now()
    readonly property var stWatchWindow: {
        const p = Media.active;
        if (!Media.playing || !p) return null;
        const t = Media.windowShowing(p) || (Media.isBrowser(p) ? null : Media.windowOf(p));
        const o = t ? t.lastIpcObject : null;
        if (!t || !o || !t.workspace) return null;
        return { cls: String(o.class || o.initialClass || ""), fullscreen: Number(o.fullscreen) || 0, workspaceId: t.workspace.id };
    }
    readonly property string stWatching: ST.watchingClass({
        playing: Media.playing,
        held: !!root.stWatchWindow && Rules.matchesApp(root.effectiveAppHolds.map(h => h.app), root.stWatchWindow.cls),
        window: root.stWatchWindow,
        shownWorkspaces: Hyprland.monitors.values.filter(m => m.activeWorkspace).map(m => m.activeWorkspace.id)
    })
    readonly property var stWant: ST.attention({
        quietIdle: screenTimeIdle.isIdle,
        inCall: root.inCall,
        saverShowing: Saver.showing,
        screensOff: Saver.screensOff,
        locked: Saver.locked,
        watching: root.stWatching
    })
    readonly property bool stLockWanted: Saver.locked
    property int stIdleSent: -1
    property string stWatchSent: ""
    property int stLockSent: -1
    function syncScreenTime() {
        const wantIdle = stWant.idle ? 1 : 0;
        const wantLock = stLockWanted ? 1 : 0;
        const st = Paths.bin + "/kuwai-screentime";
        const wasIdle = stIdleSent === 1;
        if (wantIdle !== stIdleSent || (wantIdle && stWant.watching !== stWatchSent)) {
            const fresh = wantIdle !== stIdleSent;
            stIdleSent = wantIdle;
            stWatchSent = stWant.watching;
            if (wantIdle) {
                const back = fresh ? ST.backdateSeconds(Date.now(), stQuietSince, stHeldUntil, stCounting && stWant.watching === "") : 0;
                const cmd = [st, "idle", "on", "--backdate", String(back)];
                if (stWant.watching !== "") cmd.push("--watching", stWant.watching);
                Quickshell.execDetached(cmd);
            } else {
                Quickshell.execDetached([st, "idle", "off"]);
            }
        }
        if (wantLock !== stLockSent) {
            stLockSent = wantLock;
            const lockBack = ST.lockBackdateSeconds(wasIdle, Date.now(), stQuietSince, stHeldUntil, stCounting);
            Quickshell.execDetached(wantLock
                ? [st, "lock", "on", "--backdate", String(lockBack)]
                : [st, "lock", "off"]);
        }
    }
    onStWantChanged: syncScreenTime()
    onStLockWantedChanged: syncScreenTime()
}
