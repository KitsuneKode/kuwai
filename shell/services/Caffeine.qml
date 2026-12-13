pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.config
import "idleLadder.mjs" as Ladder

Singleton {
    id: root
    property bool on: false
    property real until: 0
    property bool loaded: false
    property bool presenting: false
    readonly property bool displays: on && !presenting && Settings.caffeineEffect === "displays"
    readonly property string purpose: presenting ? "Presentation" : displays ? "Displays on" : "Keep awake"
    readonly property bool needsPower: !on && Settings.caffeineFor === "charging" && UPower.onBattery
    function toggle() { if (on) stop(); else start(Settings.caffeineFor); }
    function start(span, present = false) {
        if (!loaded) return;
        const now = Date.now();
        const end = Ladder.caffeineUntil(present ? "hour" : span || Settings.caffeineFor, now);
        if (Ladder.caffeineOver(end, now, UPower.onBattery)) {
            stop();
            return;
        }
        until = end;
        presenting = present;
        on = true;
        save();
    }
    function stop() { on = false; presenting = false; until = 0; save(); }
    property bool news: false
    onOnChanged: { news = on && loaded; if (news) newsFor.restart(); else newsFor.stop(); }
    Timer { id: newsFor; interval: Theme.markNewsMs; onTriggered: root.news = false }
    function save() {
        if (!loaded) return;
        const body = JSON.stringify({ on: on && !presenting, until: until, span: until === 0 ? "until" : until < 0 ? "charging" : "hour" }) + "\n";
        state.setText(body);
        if (Settings.caffeinePersist) savedState.setText(body);
    }
    function expire() {
        if (on && Ladder.caffeineOver(until, Date.now(), UPower.onBattery)) stop();
    }
    readonly property string endsText: !on ? "" : until === -1 ? "while charging" : until > 0 ? "until " + Dates.time(new Date(until)) : "until you turn it off"
    Timer {
        running: root.on && root.until > 0
        repeat: true
        triggeredOnStart: true
        interval: 15000
        onTriggered: root.expire()
    }
    Connections { target: UPower; function onOnBatteryChanged() { root.expire(); } }
    Connections { target: Saver; function onLockedChanged() { if (Saver.locked && root.presenting) root.stop(); else root.expire(); } }

    // Settings → Idle → Keep awake (caffeineMode):
    //   manual   the cup only (default)
    //   login    the cup comes on with each session (still ends with it: the
    //            state is in the runtime dir, so a reboot starts from the setting)
    //   work     while something you started is working — a kittymux agent,
    //            a T3 Code thread, a software update — on AC power, the laptop
    //            doesn't fall asleep from idle. Screens still dim and lock
    //            (you're away; your work isn't), and the lid and the power
    //            menu still sleep: only the idle timer waits.
    // Work running on power, whatever Keep awake says: Idle holds the screens
    // on for it (Settings.idleScreensWhileWork). Turning them off disconnects
    // an external monitor here (it sleeps deeply), and Hyprland moves its
    // workspaces onto the laptop's screen and back: agents' windows jumped.
    readonly property var workNow: {
        if (UPower.onBattery) return [];
        const r = [];
        const k = Agents.sessions.filter(x => x.state === "working" && x.src !== "t3").length;
        if (k > 0) r.push(k === 1 ? "an agent is working" : k + " agents are working");
        if (T3Code.running > 0) r.push(T3Code.running === 1 ? "a T3 thread is running" : T3Code.running + " T3 threads are running");
        if (Updates.running) r.push("an update is running");
        return r;
    }
    readonly property var reasons: Settings.caffeineMode === "work" ? workNow : []
    readonly property bool working: reasons.length > 0
    readonly property string why: working ? "Staying up: " + reasons.join(", ") : ""
    property bool runtimeReady: false
    property string runtimeText: ""
    property bool fresh: false
    property string persistedText: ""
    property bool persistedReady: false
    function startOn() {
        if (loaded || !runtimeReady || !Settings.loaded || !persistedReady) return;
        const text = fresh ? (Settings.caffeinePersist ? persistedText : "") : runtimeText;
        const got = Ladder.caffeineRead(text, Date.now(), UPower.onBattery, Settings.caffeineFor);
        until = got.until;
        on = got.on;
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
            else savedState.setText(JSON.stringify({ on: false, until: 0 }) + "\n");
        }
        function onCaffeineForChanged() { if (root.loaded && root.on && !root.presenting) root.start(Settings.caffeineFor); }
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

    // The old Caffeine (idle-inhibitor-toggle.sh → caffeine-mode.service, a
    // systemd-inhibit the island couldn't see). If it's running, this one
    // takes over: on here, the service stopped, so there's one switch and
    // the cup always tells the truth.
    Process {
        id: adopt
        command: ["sh", "-c", "systemctl --user is-active --quiet caffeine-mode.service && systemctl --user stop caffeine-mode.service && echo adopted"]
        stdout: StdioCollector {
            onStreamFinished: if (!root.on && text.trim() === "adopted") root.start(Settings.caffeineFor)
        }
    }

    // What hypridle actually obeys. Released when On goes false or the shell
    // exits, including a kill -9 (kuwai-shell restarts that way): both the
    // inhibitor and the `sleep` holding its lock die with their parent
    // (setpriv --pdeathsig). Without that every restart left one behind,
    // still blocking idle: eight of them had piled up.
    Process {
        id: hold
        running: root.loaded && root.presenting && root.swept
        command: ["setpriv", "--pdeathsig", "KILL", "--", "systemd-inhibit", "--what=idle", "--who=kuwai", "--why=Caffeine", "--mode=block",
                  "setpriv", "--pdeathsig", "KILL", "--", "sleep", "infinity"]
    }
    // Leftovers from an older shell (before the above), swept once at start.
    property bool swept: false
    Process {
        running: true
        command: ["sh", "-c", "for p in $(pgrep -f '^systemd-inhibit --what=idle --who=kuwai --why=Caffeine'); do pkill -KILL -P \"$p\"; kill -KILL \"$p\"; done 2>/dev/null; true"]
        onExited: root.swept = true
    }

    IpcHandler {
        target: "caffeine"
        function on(span: string): void { root.start(span === "1h" || span === "hour" ? "hour" : span === "charging" ? "charging" : span === "until" ? "until" : Settings.caffeineFor); }
        function off(): void { root.stop(); }
        function toggle(): void { root.toggle(); }
        function status(): string { return JSON.stringify({ on: root.on, until: root.until, ends: root.endsText, purpose: root.purpose }); }
    }
}
