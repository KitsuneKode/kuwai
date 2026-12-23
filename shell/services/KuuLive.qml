pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "kuu.mjs" as K

Singleton {
    id: root
    readonly property bool on: proc.running && !leaving
    readonly property bool hearing: on && mic
    readonly property bool hasPill: on || shown !== null
    property bool mic: false
    property bool leaving: false
    property bool again: false
    property var shown: null
    property var waiting: []
    readonly property var cue: shown || (hearing ? listening : null)
    readonly property var listening: ({ pose: "listen", line: "I'm listening.", verified: false, ring: false, ask: "", options: [] })
    readonly property string barred: K.barred({ locked: Saver.locked, away: Saver.sessionAway, sharing: Notifs.sharing })
    onBarredChanged: if (barred) stop()

    function start(listen) {
        if (barred) return "Not while " + (barred === "sharing" ? "your screen is shared." : "you're away.");
        if (on && (mic || !listen)) return "on";
        mic = listen;
        if (proc.running) { again = true; end(); return "on"; }
        leaving = false;
        shown = null;
        proc.command = K.command({ bin: Paths.bin, mic: listen, voice: Settings.kuuVoice });
        proc.running = true;
        return "on";
    }
    function end() {
        if (!proc.running) return;
        leaving = true;
        proc.running = false;
        late.restart();
    }
    function stop() {
        again = false;
        waiting = [];
        shown = null;
        end();
    }
    function toggle() { if (on) stop(); else start(true); }
    function tell(doc) {
        if (!proc.running) return false;
        proc.write(JSON.stringify(doc) + "\n");
        return true;
    }
    function say(words) {
        const text = String(words || "").trim().slice(0, 256);
        if (!text) return "Say something.";
        if (!on) {
            const got = start(false);
            if (got !== "on") return got;
        }
        if (ready) tell({ event: "say", text: text });
        else waiting = [...waiting, text].slice(-4);
        return "on";
    }
    function answer(ask, n) { return tell({ event: "answer", ask: String(ask), option: Number(n) }); }

    property bool ready: false
    function hear(raw) {
        const e = K.parse(raw);
        if (!e || leaving) return;
        if (e.event === "open" || e.event === "ready") {
            ready = true;
            for (const text of waiting) tell({ event: "say", text: text });
            waiting = [];
        }
        const next = K.cue(e);
        if (next === undefined) return;
        shown = next;
        if (next) { hold.interval = next.hold; hold.restart(); } else hold.stop();
    }
    Timer { id: hold; onTriggered: root.shown = null }
    Timer { id: late; interval: Theme.stopGraceMs; onTriggered: if (proc.running) proc.signal(9) }
    Process {
        id: proc
        stdinEnabled: true
        stdout: SplitParser { onRead: line => root.hear(line) }
        onExited: {
            late.stop();
            root.ready = false;
            root.leaving = false;
            revoke.running = true;
            if (root.again) { root.again = false; Qt.callLater(() => root.start(root.mic)); }
        }
    }

    Process { id: revoke; command: [Paths.bin + "/kuwai-act", "lease", "revoke", "agent:kuu-session"] }

    IpcHandler {
        target: "kuu"
        function on(): string { return root.start(true); }
        function off(): void { root.stop(); }
        function toggle(): void { root.toggle(); }
        function say(words: string): string { return root.say(words); }
        function answer(ask: string, n: string): bool { return root.answer(ask, n); }
        function status(): string {
            return JSON.stringify({ on: root.on, listening: root.hearing, says: root.shown ? root.shown.line : "", ask: root.shown ? root.shown.ask : "", options: root.shown ? root.shown.options : [], barred: root.barred });
        }
    }
}
