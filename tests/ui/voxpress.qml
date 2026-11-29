import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.modules.island

ShellRoot {
    id: root

    IslandBar {}

    property var probe: null
    property var lag: ({ press: [], state: [] })
    property var gaps: ({ panel: [], shut: [], split: [], merge: [], peek: [], unpeek: [] })
    property string kind: ""
    property int trial: 0
    property real changedAt: 0
    property bool waiting: false
    property string sampling: ""
    property real lastFrame: 0
    readonly property int trials: 12

    function fail(why) { console.log("UI_SMOKE_FAILED: " + why); Qt.quit(); }

    Connections {
        target: DictationLive
        function onPhaseChanged() {
            if (root.waiting && DictationLive.phase !== "" && root.changedAt === 0) root.changedAt = Date.now();
        }
    }
    function frame() {
        const t = Date.now();
        if (root.sampling !== "" && root.lastFrame > 0) root.gaps[root.sampling].push(t - root.lastFrame);
        root.lastFrame = t;
        if (!root.waiting || root.changedAt === 0) return;
        root.waiting = false;
        root.landed = t;
        settle.restart();
    }
    property real landed: 0

    Process {
        id: writer
        stdout: StdioCollector {
            onStreamFinished: {
                const t0 = Number(String(text).trim()) / 1e6;
                if (!(t0 > 0)) { root.fail("no time from the writer"); return; }
                root.t0 = t0;
            }
        }
    }
    property real t0: 0
    function write(what) {
        root.t0 = 0;
        root.changedAt = 0;
        root.waiting = true;
        writer.command = what === "press"
            ? ["sh", "-c", 'date +%s%N; printf "toggle %s\\n" "$1" > /run/test/kuwai/vox-press', "sh", String(root.trial)]
            : ["sh", "-c", 'date +%s%N; printf recording > /run/test/voxtype/state', "sh"];
        writer.running = true;
    }
    Timer {
        id: settle
        interval: 120
        onTriggered: {
            if (root.t0 <= 0) { restart(); return; }
            root.lag[root.kind].push(Math.round(root.landed - root.t0));
            reset.restart();
        }
    }
    Process { id: idler; command: ["sh", "-c", "printf idle > /run/test/voxtype/state"] }
    Timer {
        id: reset
        interval: 200
        onTriggered: {
            DictationLive.pressGuess = "";
            idler.running = true;
            next.restart();
        }
    }
    Timer {
        id: next
        interval: 900
        onTriggered: {
            if (DictationLive.phase !== "" && DictationLive.phase !== "nothing") { restart(); return; }
            DictationLive.ending = null;
            if (++root.trial >= root.trials) {
                if (root.kind === "press") { root.kind = "state"; root.trial = 0; }
                else { morph.start(); return; }
            }
            root.write(root.kind);
        }
    }
    Timer {
        id: missed
        interval: 3000
        running: root.waiting
        onTriggered: root.fail("no frame showed the take within 3 s (" + root.kind + " " + root.trial + ")")
    }

    SequentialAnimation {
        id: morph
        ScriptAction { script: { root.sampling = "panel"; root.lastFrame = 0; Island.screen = Quickshell.screens[0].name; Island.panel = "agents"; } }
        PauseAnimation { duration: 900 }
        ScriptAction { script: { root.sampling = "shut"; root.lastFrame = 0; Island.panel = ""; } }
        PauseAnimation { duration: 900 }
        ScriptAction { script: { root.sampling = ""; DictationLive.staged = true; Activities.voxState = "recording"; } }
        PauseAnimation { duration: 800 }
        ScriptAction { script: { root.sampling = "split"; root.lastFrame = 0; Island.screen = Quickshell.screens[0].name; Island.panel = "agents"; } }
        PauseAnimation { duration: 900 }
        ScriptAction { script: { root.sampling = "merge"; root.lastFrame = 0; Island.panel = ""; } }
        PauseAnimation { duration: 900 }
        ScriptAction { script: { root.sampling = "peek"; root.lastFrame = 0; Alerts.banner = { id: "mem", level: "warn", glyph: "", title: "Memory at 88%", detail: "Firefox holds 6.1 GB", panel: "" }; } }
        PauseAnimation { duration: 900 }
        ScriptAction { script: { root.sampling = "unpeek"; root.lastFrame = 0; Alerts.banner = null; } }
        PauseAnimation { duration: 900 }
        ScriptAction { script: root.report() }
    }
    function stats(list) {
        const s = list.slice().sort((a, b) => a - b);
        if (!s.length) return null;
        const at = q => s[Math.min(s.length - 1, Math.floor(q * s.length))];
        return { n: s.length, min: s[0], median: at(0.5), p95: at(0.95), max: s[s.length - 1] };
    }
    function report() {
        const out = { press: stats(lag.press), state: stats(lag.state), raw: lag, panel: stats(gaps.panel), shut: stats(gaps.shut), split: stats(gaps.split), merge: stats(gaps.merge), banner: stats(gaps.peek), unbanner: stats(gaps.unpeek) };
        console.log("VOXPRESS " + JSON.stringify(out));
        if (!out.press || out.press.n < trials) { fail("not every press was seen"); return; }
        if (!out.split || out.split.n < 5) { fail("the split drew no frames"); return; }
        console.log("UI_SMOKE_CAPTURED");
        Qt.quit();
    }

    Timer {
        interval: 1500; running: true
        onTriggered: {
            const wins = RehearsalWindows.store.list.filter(w => w && w.contentItem);
            if (!wins.length) { root.fail("the island opened no window"); return; }
            root.probe = Qt.createQmlObject('import QtQuick; Item { readonly property var w: Window.window }', wins[0].contentItem);
            if (!root.probe.w) { root.fail("no window to watch frames on"); return; }
            root.probe.w.frameSwapped.connect(root.frame);
            root.kind = "press";
            root.trial = 0;
            root.write("press");
        }
    }
}
