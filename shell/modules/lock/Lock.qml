// The lock screen (docs/ISLAND.md §9): Wayland's session lock, so nothing
// shows or takes input until PAM says yes. One surface per monitor, one
// password shared between them.
//
//   kuwai lock                     lock now (qs ipc call lock lock)
//
// The default: the shell's idle (services/Idle) and sleep guard lock here;
// hyprlock is only the fallback when the shell isn't up (bin/kuwai lock).
//
// Fail-safe: while locked, Paths.lockFlag exists (this session's, in the
// runtime dir, so it goes at a reboot or logout). If the shell
// dies while locked, Hyprland keeps the session locked (the protocol's
// promise: nothing is ever exposed) and, with misc:allow_session_lock_restore
// (hypr/kuwai/system.lua), lets a new locker take over: Quickshell's crash handler
// restarts the shell, which sees the file and locks again at once. From a
// TTY, `hyprlock` (or `kuwai restart`) does the same. Nothing you were doing
// is closed: the lock only covers the screen.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Services.Pam
import qs.config
import qs.services
import "../../services/faillock.mjs" as Faillock
import "../../services/pamTurn.mjs" as PamTurn
import "../../services/pamSession.mjs" as PamSession
import "../../services/lockOsd.mjs" as LockOsdState

Scope {
    id: root

    property bool locked: false
    signal brightnessUpdate(string output, real value, string error)
    onLockedChanged: { Saver.locked = locked; if (locked) Account.load(); syncBrightnessFeed(); }
    onSecureChanged: if (secure) { clearRecoverStamp(); lockedHint(true); }
    readonly property string face: Account.face
    readonly property int faceStamp: Account.faceStamp
    readonly property string name: Account.name
    property string password: ""
    property bool checking: false
    property string error: ""
    property int failures: 0            // bumps on every miss: the field shakes
    // The right password: the views play their unlock, then the lock goes.
    property bool leaving: false
    property real lockedAt: Date.now()
    // A notification tapped on the lock screen: opened once you're in.
    property var openAfter: null
    property string openAfterRev: ""
    onOpenAfterChanged: openAfterRev = revOf(openAfter)
    function revOf(i) { return i ? String(i.nid) + ":" + i.time + ":" + i.count + ":" + i.rev : ""; }
    function pendingOpen() {
        const i = openAfter;
        if (!i || i.discard || Notifs.items.indexOf(i) < 0) return null;
        return revOf(i) === openAfterRev ? i : null;
    }
    Timer { id: release; interval: Theme.unlockReleaseMs; onTriggered: {
        root.unlocked();
        root.leaving = false;
        const go = root.pendingOpen();
        root.openAfter = null;
        if (go) Notifs.activate(go);
        else welcomeLater.restart();
    } }
    Timer { id: welcomeLater; interval: 520; onTriggered: Moments.welcomeBack(root.lockedAt) }

    readonly property string flag: Paths.lockFlag
    function lock() {
        if (locked && !leaving) return;
        password = ""; error = ""; checking = false; held = ""; note = ""; challenge = ""; fingerSaid = "";
        release.stop(); leaving = false;
        welcomeLater.stop();
        lockedAt = Date.now();
        openAfter = null;
        missed = false;
        Omarchy.refreshPam();
        Hyde.refresh();
        recount();
        enrolled.running = true;
        lockMarker.request(true);
        Island.putAway();
        locked = true;
        fading = false;
        // Type the password in your first layout, not whatever was last on.
        Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", "0"]);
    }
    function lockedHint(on) {
        if (Quickshell.env("KUWAI_SANDBOX_SESSION")) return;
        hint.wanted = on;
        if (hint.running || hint.sent === on) return;
        hint.sent = on;
        hint.command = ["busctl", "--system", "--timeout=2s", "call", "org.freedesktop.login1", "/org/freedesktop/login1/session/auto",
            "org.freedesktop.login1.Session", "SetLockedHint", "b", on ? "true" : "false"];
        hint.running = true;
    }
    Process {
        id: hint
        property bool wanted: false
        property bool sent: false
        onRunningChanged: if (!running && wanted !== sent) Qt.callLater(flush)
        function flush() { root.lockedHint(wanted); }
    }
    function clearRecoverStamp() {
        Quickshell.execDetached(["rm", "-f", "--", Paths.runtime + "/kuwai/lock-recover"]);
    }
    function unlocked() {
        fingerAgain.stop();
        lockMarker.request(false);
        clearRecoverStamp();
        locked = false;
        lockedHint(false);
    }
    LockMarker { id: lockMarker; path: root.flag }
    // Started (or restarted after a crash) while the flag says locked: lock again.
    FileView {
        path: root.flag
        printErrors: false
        onLoaded: if (!root.locked) { console.warn("lock: the session was locked when the shell stopped; locking again"); root.lock(); }
    }
    property var tries: Faillock.DEFAULTS
    property int fails: 0
    property real lockedUntil: 0
    property real now: Date.now()
    readonly property int lockLeft: Math.max(0, Math.ceil((lockedUntil - now) / 1000))
    property bool missed: false
    onLockLeftChanged: {
        if (lockLeft > 0) error = Faillock.lockedWords(lockLeft);
        else if (lockedUntil > 0) { lockedUntil = 0; fails = 0; error = ""; listen(); }
    }
    Timer { interval: 1000; repeat: true; running: root.locked && !Saver.screensOff && root.lockedUntil > root.now; onTriggered: root.now = Date.now() }
    Connections {
        target: Saver
        function onScreensOffChanged() {
            if (Saver.screensOff && !root.leaving) root.openAfter = null;
            if (!Saver.screensOff && root.locked && root.lockedUntil > 0) root.now = Date.now();
        }
    }
    Connections {
        target: Idle
        function onLockRestingChanged() { if (Idle.lockResting && !root.leaving) root.openAfter = null; }
    }
    FileView {
        path: "/etc/security/faillock.conf"
        printErrors: false
        onLoaded: root.tries = Faillock.parseConf(text())
    }
    Process {
        id: tally
        command: ["faillock", "--user", Quickshell.env("USER") || ""]
        stdout: StdioCollector {
            onStreamFinished: {
                root.now = Date.now();
                const t = Faillock.tally(text, root.now, root.tries);
                root.fails = t.fails;
                root.lockedUntil = t.lockedUntil;
                if (root.lockLeft > 0) root.error = Faillock.lockedWords(root.lockLeft);
                else if (root.missed) root.error = Faillock.missWords(t.fails, root.tries);
            }
        }
    }
    function recount() { tally.running = false; tally.running = true; }
    property bool fingers: false
    property bool talking: false
    property bool asked: false
    readonly property bool fingerReady: fingers && talking && !asked && !checking && !leaving
    Process {
        id: enrolled
        command: ["sh", "-c", 'command -v fprintd-list >/dev/null && fprintd-list "$1" 2>/dev/null | grep -q "#[0-9]" && grep -qs pam_fprintd /etc/pam.d/login /etc/pam.d/system-login /etc/pam.d/system-local-login /etc/pam.d/system-auth "/etc/pam.d/$2"', "sh", Quickshell.env("USER") || "", root.pamFinger]
        onExited: code => { root.fingers = code === 0; root.listen(); }
    }
    Timer { id: fingerAgain; interval: 1500; onTriggered: root.listen() }
    readonly property string pamPassword: Omarchy.lockPam.password
    readonly property string pamFinger: Omarchy.lockPam.finger
    onPamFingerChanged: if (locked && !leaving && !talking) { enrolled.running = false; enrolled.running = true; }
    property bool fingerTurn: false
    property bool gaveWord: false
    property string fingerSaid: ""
    Timer { id: fingerSaidFor; interval: 4000; onTriggered: root.fingerSaid = "" }
    property var pamRun: PamSession.session()
    function listen() {
        if (!fingers || !locked || leaving || lockLeft > 0 || talking) return;
        held = ""; asked = false; note = "";
        talking = true;
        startPam(true);
    }
    function startPam(finger) {
        fingerTurn = finger;
        gaveWord = false;
        PamSession.begin(pamRun, finger);
        pam.start();
    }
    function answer(word) {
        gaveWord = true;
        pam.respond(word);
    }
    property string challenge: ""
    property string note: ""
    property string held: ""
    function submit() {
        if (leaving || password === "") return;
        if (lockLeft > 0) { password = ""; failures++; return; }
        if (challenge !== "") {
            const word = password;
            password = ""; challenge = ""; checking = true;
            answer(word);
            return;
        }
        if (checking) return;
        error = "";
        missed = false;
        if (asked) {
            const word = password;
            asked = false; checking = true;
            answer(word);
            return;
        }
        held = password;
        checking = true;
        if (talking) {
            if (PamSession.submitDuring(pamRun, pamFinger !== pamPassword) === "switch") { pam.abort(); afterAbort(); }
            return;
        }
        note = "";
        talking = true;
        startPam(false);
    }
    function afterAbort() {
        if (!PamSession.settled(pamRun, pam.active)) return;
        talking = true;
        Qt.callLater(() => root.startPam(false));
    }

    PamContext {
        id: pam
        config: root.fingerTurn ? root.pamFinger : root.pamPassword
        onActiveChanged: if (!active) root.afterAbort()
        onPamMessage: {
            if (!responseRequired) {
                root.note = PamTurn.note(message);
                if (root.fingerTurn && PamTurn.fingerMiss(message)) { root.fingerSaid = root.note; fingerSaidFor.restart(); }
                return;
            }
            root.note = "";
            if (PamTurn.kind(message, responseVisible) === "password") {
                if (root.held === "") { root.asked = true; root.checking = false; return; }
                const p = root.held;
                root.held = "";
                root.answer(p);
                return;
            }
            root.checking = false;
            root.password = "";
            root.challenge = PamTurn.label(message);
        }
        onCompleted: result => {
            const end = PamSession.finish(root.pamRun, result === PamResult.Success);
            if (end === "stale") return;
            root.talking = false;
            root.asked = false;
            root.checking = false;
            root.challenge = "";
            root.held = "";
            root.note = "";
            if (end === "unlock") {
                root.password = "";
                root.fingerSaid = "";
                root.fails = 0; root.lockedUntil = 0; root.missed = false;
                root.leaving = true;
                release.restart();
            } else {
                const failed = PamTurn.failure(result === PamResult.Error ? "error" : result === PamResult.MaxTries ? "maxtries" : "failed", root.fingerTurn && !root.gaveWord);
                root.password = "";
                root.openAfter = null;
                if (result === PamResult.Error) {
                    if (root.error === "") root.error = failed.error;
                } else {
                    root.error = failed.error;
                    root.missed = failed.missed;
                    root.failures++;
                    root.recount();
                }
                fingerAgain.restart();
            }
        }
        onError: err => {
            if (!PamSession.current(root.pamRun)) return;
            root.talking = false;
            root.asked = false;
            root.checking = false;
            root.challenge = "";
            root.held = "";
            root.note = "";
            root.password = "";
            root.openAfter = null;
            root.error = "Couldn't check the password. Try again";
            root.failures++;
        }
    }

    // One lock surface per screen. Quickshell only builds those for the
    // screens it already has, and it will not build a new one for a screen
    // it already tracked. Turning the screens off (hypridle) drops the Acer
    // off the bus; it comes back as a new monitor, the old surface died with
    // the old output, and the laptop panel (which never disconnects) is the
    // only place the lock still shows. A new lock from this same process is
    // refused (Quickshell keeps the old one alive so the session can't fail
    // open: "Failed to acquire session lock", and Hyprland's crash screen),
    // so restart the shell instead: the process going away releases the
    // lock, allow_session_lock_restore lets the new one take it, and the
    // flag tells it to. Only once the lock is confirmed: a locker still
    // waiting for "locked" makes Hyprland ignore the next.
    //
    // Quickshell 0.3.2 does give a returning screen its lock surface (Hyprland's
    // log, 2026-11-20: a new lock surface on DP-3 as it came back), and the
    // restart was what you saw: the process holding the lock went away, so
    // Hyprland showed its "lock screen died" screen until the new shell locked
    // again, at every wake while locked. So it restarts only when a screen is
    // still without a lock surface once the screens have settled.
    readonly property bool secure: lockLoader.item ? lockLoader.item.secure : false
    property var lockSurfaces: []        // the live WlSessionLockSurfaces (they register below)
    function uncovered() {
        const have = lockSurfaces.filter(s => s && s.screen).map(s => s.screen.name);
        return Quickshell.screens.map(s => s.name).filter(n => have.indexOf(n) < 0);
    }
    function resurface() {
        if (!locked || !secure) return;
        const missing = uncovered();
        if (!missing.length) {
            console.info("lock: a monitor came back while locked; its lock surface is there");
            return;
        }
        console.warn("lock: " + missing.join(", ") + " came back without a lock surface; restarting the shell to cover it");
        Quickshell.execDetached([Paths.bin + "/kuwai-shell"]);
    }
    Timer { id: relockWait; interval: 2000; onTriggered: root.resurface() }
    readonly property bool wantBrightnessFeed: root.locked
    property string brightnessSock: ""
    property int feedBackoffMs: 250
    onWantBrightnessFeedChanged: syncBrightnessFeed()
    function syncBrightnessFeed() {
        if (!wantBrightnessFeed) {
            feedRestart.stop();
            feedBackoffMs = 250;
            brightnessFeed.connected = false;
            return;
        }
        if (brightnessSock !== "") brightnessFeed.connected = true;
        else if (!brightnessFind.running) brightnessFind.running = true;
    }
    function scheduleFeedRestart() {
        if (!wantBrightnessFeed || feedRestart.running) return;
        feedRestart.interval = feedBackoffMs;
        feedBackoffMs = Math.min(30000, feedBackoffMs * 2);
        feedRestart.start();
    }
    Process {
        id: brightnessFind
        command: [Paths.bin + "/kuwai-brightness", "socket"]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim();
                if (!p.startsWith("/")) return;
                root.brightnessSock = p;
                if (root.wantBrightnessFeed) brightnessFeed.connected = true;
            }
        }
        onExited: code => { if (code !== 0 && root.wantBrightnessFeed) root.scheduleFeedRestart(); }
    }
    Socket {
        id: brightnessFeed
        path: root.brightnessSock
        onConnectedChanged: {
            if (connected) { root.feedBackoffMs = 250; write('{"action":"watch","part":"osd"}\n'); flush(); }
            else if (root.wantBrightnessFeed) root.scheduleFeedRestart();
        }
        onError: if (root.wantBrightnessFeed) root.scheduleFeedRestart()
        parser: SplitParser {
            onRead: line => {
                let ev;
                try { ev = JSON.parse(line); } catch (e) { return; }
                const parsed = LockOsdState.parseBrightnessEvent(ev);
                if (parsed) root.brightnessUpdate(parsed.output, parsed.value, parsed.error);
            }
        }
    }
    Timer {
        id: feedRestart
        interval: 250
        onTriggered: {
            if (!root.wantBrightnessFeed || brightnessFeed.connected) return;
            if (!brightnessFind.running) brightnessFind.running = true;
        }
    }
    Timer {
        id: claimGuard
        interval: Theme.lockClaimMs / 2
        running: root.locked && !root.secure && !root.leaving
        onTriggered: if (!recoverProc.running) recoverProc.running = true
    }
    Process {
        id: recoverProc
        command: [Paths.bin + "/kuwai-lock-recover"]
    }
    Timer {
        interval: Theme.lockClaimMs
        running: root.locked && !root.secure && !root.leaving
        onTriggered: otherLocker.running = true
    }
    Process {
        id: otherLocker
        command: [Paths.bin + "/kuwai-lock-recover", "--confirmed"]
        onExited: code => {
            if (code !== 0 || !root.locked || root.secure) return;
            console.warn("lock: hyprlock holds the session lock; this shell stands down so the next lock is its own");
            release.stop();
            root.unlocked();
            root.leaving = false;
        }
    }
    Connections {
        target: typeof Hyprland !== "undefined" ? Hyprland : null
        function onRawEvent(event) {
            if (!root.locked) return;
            if (event.name === "monitoradded" || event.name === "monitoraddedv2") relockWait.restart();
        }
    }
    Loader {
        id: lockLoader
        active: true
        sourceComponent: lockFace
    }
    Component {
        id: lockFace
        WlSessionLock {
            locked: root.locked
            WlSessionLockSurface {
                id: lockSurface
                color: Theme.desktop          // under the wallpaper; with none, the desktop's own ground
                Component.onCompleted: root.lockSurfaces = root.lockSurfaces.concat([lockSurface])
                Component.onDestruction: root.lockSurfaces = root.lockSurfaces.filter(x => x !== lockSurface)
                readonly property alias view: face
                LockView { id: face; anchors.fill: parent; lock: root; screenName: lockSurface.screen ? lockSurface.screen.name : "" }
            }
        }
    }

    // ── Fade before the lock (services/Idle, or hypridle's `kuwai fade`): any
    // input is activity and the lock never comes. Click-through.
    property bool fading: false
    Connections { target: Idle; function onFadingChanged() { root.fading = Idle.fading && !root.locked; } }
    IdleFade { fading: root.fading }
    IpcHandler {
        target: "fade"
        function start(): void { if (!root.locked) root.fading = true; }
        function stop(): void { root.fading = false; }
    }

    IpcHandler {
        target: "lock"
        function lock(): void { root.lock(); }
        // "locked" only once the compositor confirms the lock (secure):
        // what `kuwai lock --wait` waits for before the machine may sleep.
        function state(): string { return root.secure ? "locked" : root.locked ? "locking" : "unlocked"; }
        function keys(): string {
            if (!Quickshell.env("KUWAI_SANDBOX_SESSION")) return "";
            const s = root.lockSurfaces.find(x => x && x.view.focusedItem) || root.lockSurfaces[0];
            return JSON.stringify(Object.assign({ typed: root.password.length, screens: root.lockSurfaces.length }, s ? s.view.report() : {}));
        }
        function status(): string { return JSON.stringify({ secure: root.secure, requested: root.locked }); }
    }
}
