import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.config
import qs.services
import "../../services/drawGestures.mjs" as Draw

Scope {
    id: root
    readonly property bool armed: Settings.loaded && Settings.drawGestures && !Saver.sessionAway
    readonly property bool forward: Settings.drawForward
    readonly property string ignored: Settings.drawIgnore
    readonly property var assignments: Settings.drawActions
    readonly property var actions: armed ? assignments.map(id => Draw.action(KeyBinds.byAid[id])) : []
    property bool holding: false
    property bool inking: false
    property var stroke: null
    property var points: []
    property int serial: 0
    property string code: ""
    property string preview: ""
    property string phase: ""
    property var output: null
    readonly property int slot: Draw.strokes.findIndex(d => d.code === code)
    readonly property var choice: slot >= 0 ? actions[slot] : null
    readonly property bool confirming: phase === "ask"

    function reset() {
        grace.stop();
        expiry.stop();
        hints.stop();
        holding = inking = false;
        phase = "";
        stroke = null;
        points = [];
        output = null;
        preview = code = "";
    }
    function sync() {
        reset();
        if (!Settings.loaded) return;
        const safe = /^[a-zA-Z0-9_., +:-]*$/.test(ignored);
        Hyprland.dispatch("kuwai.draw_config(" + (armed && safe ? "true" : "false") + ",'" + (safe ? ignored : "") + "'," + forward + ")");
    }
    onArmedChanged: Qt.callLater(sync)
    onForwardChanged: Qt.callLater(sync)
    onIgnoredChanged: Qt.callLater(sync)
    onActionsChanged: if (stroke) reset()
    Component.onCompleted: Qt.callLater(sync)

    function run() {
        if (armed && choice && preview === code && Draw.eligible(choice))
            Hyprland.dispatch("kuwai.draw_run(" + serial + ",'" + choice.aid + "'," + confirming + ")");
        reset();
    }
    function read(data) {
        if (!armed || !data.startsWith("kuwai:draw:")) return;
        const m = /^kuwai:draw:(\d+):(begin|move|end|cancel)(?::(-?\d+):(-?\d+))?$/.exec(data);
        if (!m) return;
        const id = Number(m[1]), kind = m[2], x = Number(m[3]), y = Number(m[4]);
        if (kind === "cancel") {
            if (id === serial) reset();
            return;
        }
        if (!Number.isFinite(x) || !Number.isFinite(y)) return;
        if (kind === "begin") {
            reset();
            serial = id;
            stroke = Draw.begin(x, y);
            phase = "draw";
            expiry.restart();
            hints.restart();
        } else if (!stroke || id !== serial || confirming || phase === "miss") return;
        const screen = Quickshell.screens.find(s => x >= s.x && x < s.x + s.width && y >= s.y && y < s.y + s.height);
        if (!screen || (output && screen !== output)) {
            Hyprland.dispatch("kuwai.draw_cancel(" + serial + ")");
            reset();
            return;
        }
        output = screen;
        Draw.add(stroke, x, y);
        const next = Draw.recognize(stroke);
        if (code !== next) preview = "";
        code = next;
        if (code) { hints.stop(); phase = "draw"; }
        points = stroke.path.map(p => ({ x: p.x - screen.x, y: p.y - screen.y }));
        if (Math.hypot(x - stroke.path[0].x, y - stroke.path[0].y) >= Theme.s2) inking = true;
        if (kind !== "end") return;
        if (!choice || preview !== code) {
            if (!code || code === "cancel") reset();
            else { phase = "miss"; expiry.restart(); }
        } else if (choice.confirm) {
            phase = "ask";
            expiry.restart();
        } else run();
    }
    Timer {
        id: hints
        interval: Theme.holdShortMs
        onTriggered: if (!root.code && root.stroke) root.phase = "hints"
    }
    Timer {
        id: expiry
        interval: root.confirming ? Theme.undoMs : root.phase === "miss" ? Theme.holdShortMs : Theme.answerMs * 3
        onTriggered: {
            if (root.confirming && root.holding) {
                grace.restart();
                return;
            }
            Hyprland.dispatch("kuwai.draw_cancel(" + root.serial + ")");
            root.reset();
        }
    }
    Timer { id: grace; interval: Theme.holdMs + Theme.exitMs; onTriggered: root.reset() }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "configreloaded") root.sync();
            else if (event.name === "custom") root.read(String(event.data || ""));
        }
    }
    LazyLoader {
        active: !!root.output && !!root.stroke && (root.inking || root.phase === "hints")
        PanelWindow {
            id: win
            screen: root.output
            anchors { top: true; left: true; right: true; bottom: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "kuwai.draw"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            mask: Region { item: root.confirming ? guide.prompt : null }
            DrawGuide {
                id: guide
                anchors.fill: parent
                phase: root.phase
                code: root.code
                points: root.points
                actions: root.actions
                onHoldingChanged: root.holding = holding
                onAccepted: if (root.confirming) root.run()
                onDismissed: root.reset()
                Connections {
                    target: guide.Window.window
                    function onFrameSwapped() {
                        if (root.phase === "draw" && root.choice) root.preview = root.code;
                    }
                }
            }
        }
    }
}
