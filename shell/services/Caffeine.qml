pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.config
import "idleLadder.mjs" as Ladder

Singleton {
    id: root
    property string mode: "off"
    property real until: 0
    property bool loaded: false
    JobHolds {
        id: jobs
        available: root.loaded && root.mode === "off" && (!Saver.sessionAway || !holdsLock)
        policy: Settings.idleJobHold
        working: root.loaded && root.workNow.length > 0
    }
    readonly property bool jobActive: jobs.active && jobs.holdsLock
    readonly property real jobDeadline: jobs.deadline
    readonly property bool on: mode !== "off" || jobActive
    readonly property bool presenting: mode === "presentation"
    readonly property bool stayAwake: mode === "stay"
    readonly property bool holdsUnlocked: Ladder.caffeineHoldsUnlocked(mode) || jobActive
    readonly property bool notificationsHeld: presenting
    readonly property bool displays: mode === "normal" && Settings.caffeineEffect === "displays"
    readonly property string label: jobActive ? jobs.title : presenting ? "Presentation" : stayAwake ? "Stay awake" : "Caffeine"
    readonly property string icon: holdsUnlocked ? "sun" : "coffee"
    readonly property string purpose: jobActive ? jobs.title : presenting ? "Presentation" : stayAwake ? "Stay awake" : displays ? "Displays on" : "Keep awake"
    readonly property string markText: holdsUnlocked
        ? label + " · Automatic lock paused" + (presenting ? " · Notifications held" : "") + " · " + endsText
        : "Caffeine on, " + endsText
    readonly property bool needsPower: !on && Settings.caffeineFor === "charging" && UPower.onBattery
    function toggle() { if (on) stop(); else start(Settings.caffeineFor); }
    function toggleStay() { stay("toggle"); }
    function stay(arg) {
        const step = Ladder.stayStep(arg, mode);
        if (step.op === "start") begin("stay", step.span);
        else if (step.op === "stop") stop();
    }
    function present(span) { begin("presentation", Ladder.caffeineSpan(span, "hour")); }
    function start(span, present = false) {
        if (present) begin("presentation", Ladder.caffeineSpan(span, "hour"));
        else begin("normal", span || Settings.caffeineFor);
    }
    function begin(next, span) {
        if (!loaded) return;
        if (Ladder.caffeineHoldsUnlocked(next) && Saver.locked) return;
        const now = Date.now();
        const end = Ladder.caffeineUntil(span, now);
        if (Ladder.caffeineOver(end, now, UPower.onBattery)) {
            stop();
            return;
        }
        until = end;
        mode = next;
        save();
    }
    function stop() { jobs.cancel(); mode = "off"; until = 0; save(); }
    property bool news: false
    onOnChanged: { news = on && loaded; if (news) newsFor.restart(); else newsFor.stop(); }
    Timer { id: newsFor; interval: Theme.markNewsMs; onTriggered: root.news = false }
    function save() {
        if (!loaded) return;
        state.setText(Ladder.caffeineWrite(mode, until));
        if (Settings.caffeinePersist) savedState.setText(Ladder.caffeineWrite(mode, until, true));
    }
    function expire() {
        if (on && Ladder.caffeineOver(until, Date.now(), UPower.onBattery)) stop();
    }
    function afterLock() {
        if (Saver.locked && holdsUnlocked) stop();
        else expire();
    }
    readonly property string endsText: !on ? "" : jobActive ? "until the job ends or " + Dates.time(new Date(jobs.deadline)) : until === -1 ? "while charging" : until > 0 ? "until " + Dates.time(new Date(until)) : "until you turn it off"
    Timer {
        running: root.on && root.until > 0
        repeat: true
        triggeredOnStart: true
        interval: 15000
        onTriggered: root.expire()
    }
    Connections { target: UPower; function onOnBatteryChanged() { root.expire(); } }
    Connections { target: Saver; function onLockedChanged() { root.afterLock(); } }

    readonly property var workNow: {
        if (UPower.onBattery) return [];
        const r = [];
        const k = Agents.everySession.filter(x => x.state === "working" && x.src !== "t3").length;
        if (k > 0) r.push(k === 1 ? "an agent is working" : k + " agents are working");
        if (T3Code.alive && T3Code.atWork > 0) r.push(T3Code.atWork === 1 ? "a T3 thread is running" : T3Code.atWork + " T3 threads are running");
        if (Updates.running) r.push("an update is running");
        return r;
    }
    readonly property bool lockAndWork: Settings.idleJobHold === "awake"
    readonly property var reasons: !lockAndWork ? (Settings.caffeineMode === "work" ? workNow : [])
        : Ladder.awakeReasons(workNow, UPower.onBattery ? 0 : AgentDesktops.count, !UPower.onBattery && jobs.active)
    readonly property bool working: reasons.length > 0
    readonly property string why: working ? "Staying up: " + reasons.join(", ") : ""
    Timer {
        interval: 10 * 60000; repeat: true
        running: Saver.sessionAway && root.working
        onTriggered: Agents.now = Date.now()
    }
    property bool runtimeReady: false
    property string runtimeText: ""
    property bool fresh: false
    property string persistedText: ""
    property bool persistedReady: false
    function startOn() {
        if (loaded || !runtimeReady || !Settings.loaded || !persistedReady) return;
        const text = fresh ? (Settings.caffeinePersist ? persistedText : "") : runtimeText;
        const got = Ladder.caffeineRead(text, Date.now(), UPower.onBattery, Settings.caffeineFor, fresh || Saver.locked);
        until = got.until;
        mode = got.mode;
        loaded = true;
        if (fresh && !on && Settings.caffeineMode === "login") start(Settings.caffeineFor);
        else if (!fresh || on || text) save();
        adopt.running = true;
    }
    Connections {
        target: Settings
        function onLoadedChanged() { if (Settings.loaded) root.startOn(); }
        function onCaffeinePersistChanged() {
            if (!root.loaded) return;
            if (Settings.caffeinePersist) root.save();
            else savedState.setText(Ladder.caffeineWrite("off", 0, true));
        }
        function onCaffeineForChanged() { if (root.loaded && root.mode === "normal") root.start(Settings.caffeineFor); }
    }
    FileView {
        id: savedState
        path: Paths.stateHome + "/kuwai/caffeine"
        printErrors: false
        onLoaded: { root.persistedText = text(); root.persistedReady = true; root.startOn(); }
        onLoadFailed: { root.persistedText = ""; root.persistedReady = true; root.startOn(); }
    }
    FileView {
        id: state
        path: Paths.runtime + "/kuwai/caffeine"
        printErrors: false
        onLoaded: { root.runtimeText = text(); root.runtimeReady = true; root.startOn(); }
        onLoadFailed: { root.runtimeReady = true; root.fresh = true; root.startOn(); }
    }

    Process {
        id: adopt
        command: ["sh", "-c", "systemctl --user is-active --quiet caffeine-mode.service && systemctl --user stop caffeine-mode.service && echo adopted"]
        stdout: StdioCollector {
            onStreamFinished: if (!root.on && text.trim() === "adopted") root.start(Settings.caffeineFor)
        }
    }

    StreamWatch {
        id: hold
        description: "idle inhibitor"
        wanted: root.loaded && root.holdsUnlocked && root.swept
        command: ["setpriv", "--pdeathsig", "KILL", "--", "systemd-inhibit", "--what=idle", "--who=kuwai", "--why=Caffeine", "--mode=block",
                  "setpriv", "--pdeathsig", "KILL", "--", "sleep", "infinity"]
    }
    property bool swept: false
    Process {
        running: true
        command: ["sh", "-c", "for p in $(pgrep -f '^systemd-inhibit --what=idle --who=kuwai --why=Caffeine'); do pkill -KILL -P \"$p\"; kill -KILL \"$p\"; done 2>/dev/null; true"]
        onExited: root.swept = true
    }

    IpcHandler {
        target: "caffeine"
        function on(span: string): void { root.start(Ladder.caffeineSpan(span, Settings.caffeineFor)); }
        function off(): void { root.stop(); }
        function toggle(): void { root.toggle(); }
        function stay(arg: string): void { root.stay(arg); }
        function present(span: string): void { root.present(span); }
        function track(kind: string, pid: string, start: string): bool { return jobs.track(kind, pid, start); }
        function status(): string {
            return JSON.stringify({ on: root.on, mode: root.jobActive ? "job" : root.mode, jobPolicy: jobs.policy, until: root.jobActive ? jobs.deadline : root.until, ends: root.endsText, purpose: root.purpose,
                holdsUnlocked: root.holdsUnlocked, stayAwake: root.stayAwake, presenting: root.presenting, notificationsHeld: root.notificationsHeld });
        }
    }
}
