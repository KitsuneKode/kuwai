import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.config
import qs.services
import "companion.mjs" as K

Scope {
    id: root
    readonly property bool allowed: (Settings.voiceCompanion || KuuLive.hasPill) && !DictationLive.hidden && !Saver.away && !Saver.showing && Clipboard.recSince <= 0
    property var reply: null
    FileView {
        path: root.allowed ? DictationLive.dir + "/wake-speaking.json" : ""
        watchChanges: root.allowed
        printErrors: false
        onFileChanged: reload()
        onLoadFailed: root.forget()
        onLoaded: {
            root.reply = root.allowed ? K.speech(text(), Date.now()) : null;
            if (root.reply) {
                expire.interval = root.reply.left;
                expire.restart();
            } else expire.stop();
        }
    }
    Timer { id: expire; onTriggered: root.reply = null }
    function forget() { expire.stop(); reply = null; }
    onAllowedChanged: if (!allowed) forget()
    readonly property var cue: allowed ? KuuLive.cue || K.cue(DictationLive.phase, DictationLive.waking, DictationLive.seen, reply) : null
    readonly property var focus: cue ? Hyprland.activeToplevel : null
    readonly property var desktop: cue ? Hyprland.focusedWorkspace : null
    readonly property string output: cue ? Screens.focusedName : ""
    property bool otherSide: false
    function moveAside() { if (cue) otherSide = !otherSide; }
    property string turn: ""
    property int seq: 0
    property var dock: null
    readonly property bool folding: !!dock && dock.state === "fold"
    signal folded()
    signal fresh()
    function tell(state, monitor, at) {
        seq++;
        dock = K.dockWish(turn, seq, state, monitor, at);
        if (folding) foldWait.restart(); else foldWait.stop();
    }
    function openAt(monitor, at) { if (turn) tell("open", monitor, at); }
    function foldOn(monitor) { if (dock && dock.state === "open" && dock.monitor === monitor) tell("fold", monitor, dock); }
    function foldDone() { foldWait.stop(); if (folding) folded(); }
    function leave() {
        if (dock && dock.state !== "gone") tell("gone", dock.monitor, null);
        turn = "";
    }
    FileView {
        path: root.folding ? Paths.runtime + "/kuwai/voxtype-pill-seat.json" : ""
        watchChanges: root.folding
        printErrors: false
        onFileChanged: reload()
        onLoaded: if (root.folding && K.folded(text(), root.seq)) root.foldDone()
    }
    Timer { id: foldWait; interval: Theme.exitMs + Theme.handoffMs; onTriggered: root.foldDone() }
    IpcHandler {
        target: "companion"
        function move(): void { root.moveAside(); }
    }
    onFocusChanged: if (focus) refresh.restart()
    onCueChanged: {
        if (cue) {
            if (!turn) { turn = "t_" + Date.now(); fresh(); }
            refresh.restart();
        } else {
            otherSide = false;
            leave();
        }
    }
    Timer {
        id: refresh
        interval: Theme.durInstant
        onTriggered: if (root.cue) Hyprland.refreshToplevels()
    }

    Variants {
        model: Quickshell.screens
        delegate: Scope {
            id: seat
            required property var modelData
            readonly property bool safe: root.allowed && !Saver.isOutputOff(modelData.name)
            readonly property bool here: safe && root.output === modelData.name && !!root.cue
            property var last: null
            function sync() {
                if (here) { hold.stop(); last = root.cue; }
                else if (!safe) { hold.stop(); last = null; }
                else if (last) hold.restart();
            }
            onHereChanged: { if (!here) root.foldOn(modelData.name); sync(); }
            onSafeChanged: sync()
            Component.onCompleted: sync()
            Connections {
                target: root
                function onCueChanged() { seat.sync(); }
            }
            Timer { id: hold; interval: Theme.exitMs; onTriggered: if (!seat.here) seat.last = null }
            LazyLoader {
                active: seat.safe && !!seat.last
                PanelWindow {
                    id: win
                    screen: seat.modelData
                    anchors { left: true; top: true }
                    exclusionMode: ExclusionMode.Ignore
                    WlrLayershell.namespace: "kuwai.companion"
                    WlrLayershell.layer: WlrLayer.Overlay
                    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                    color: "transparent"
                    readonly property real cardWidth: Math.min(card.implicitWidth, Theme.screenSize(seat.modelData, "width", card.implicitWidth))
                    property real spanX: 0
                    property real spanY: 0
                    implicitWidth: cardWidth + spanX
                    implicitHeight: card.implicitHeight + spanY
                    property bool ready: false
                    readonly property bool moving: !Theme.reduceMotion
                    readonly property var client: root.focus && root.focus.workspace && root.focus.workspace.monitor
                        && root.focus.workspace.monitor.name === seat.modelData.name ? root.focus.lastIpcObject : null
                    readonly property var perch: K.perch(seat.modelData, client, cardWidth, card.implicitHeight, Theme.s4, root.otherSide)
                    property real homeX: perch.x
                    property real homeY: perch.y
                    readonly property real atX: homeX + card.x
                    readonly property real atY: homeY + card.y
                    margins.left: Math.round(homeX)
                    margins.top: Math.round(homeY)
                    function land() {
                        fly.stop();
                        spanX = 0;
                        spanY = 0;
                        homeX = perch.x;
                        homeY = perch.y;
                        card.x = 0;
                        card.y = 0;
                    }
                    function go() {
                        if (!(ready && moving && seat.here)) { land(); return; }
                        if (fly.running && homeX + flyX.to === perch.x && homeY + flyY.to === perch.y) return;
                        const path = K.travel({ x: atX, y: atY }, perch, cardWidth, card.implicitHeight);
                        if (!path) { land(); return; }
                        fly.stop();
                        spanX = path.width - cardWidth;
                        spanY = path.height - card.implicitHeight;
                        homeX = path.x;
                        homeY = path.y;
                        card.x = path.from.x;
                        card.y = path.from.y;
                        flyX.to = path.to.x;
                        flyY.to = path.to.y;
                        fly.start();
                    }
                    property bool pendingHop: false
                    function hop() {
                        if (pendingHop) return;
                        if (ready && moving && docked && root.dock && root.dock.state === "open" && root.dock.monitor === seat.modelData.name) {
                            pendingHop = true;
                            root.foldOn(seat.modelData.name);
                        } else go();
                    }
                    Connections {
                        target: root
                        function onFresh() { win.sayOpen(); }
                        function onFolded() {
                            if (!win.pendingHop) return;
                            win.pendingHop = false;
                            win.go();
                        }
                    }
                    onPerchChanged: hop()
                    readonly property bool docked: seat.here && ready && !fly.running && !pendingHop
                        && Math.abs(homeX - perch.x) + Math.abs(homeY - perch.y) < 1
                    function sayOpen() {
                        if (!docked) return;
                        const c = card.character;
                        root.openAt(seat.modelData.name, K.dock(
                            { width: Theme.screenSize(seat.modelData, "width", 0), height: Theme.screenSize(seat.modelData, "height", 0) },
                            { x: homeX + c.x, y: homeY + c.y, w: c.width, h: c.height },
                            { inset: Theme.s4, gap: Theme.s2, minW: Theme.sp(Theme.tagMaxW), minH: Theme.sp(Theme.s5 * 3),
                              maxW: Theme.sp(Theme.cardWNarrow), prefer: root.otherSide ? "right" : "left" }));
                    }
                    onDockedChanged: sayOpen()
                    ParallelAnimation {
                        id: fly
                        NumberAnimation { id: flyX; target: card; property: "x"; duration: Theme.durSettle; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
                        NumberAnimation { id: flyY; target: card; property: "y"; duration: Theme.durSettle; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
                        onFinished: win.land()
                    }
                    readonly property bool landed: seat.here && card.opacity > 0.98 && !fly.running
                        && Math.abs(homeX - perch.x) + Math.abs(homeY - perch.y) < 1
                    mask: Region { item: win.landed ? card.character : null }
                    Component.onCompleted: { land(); ready = true; }
                    Connections {
                        target: root
                        function onDesktopChanged() {
                            if (seat.here && root.desktop && win.moving) swoop.restart();
                        }
                    }
                    NumberAnimation {
                        id: swoop
                        target: card; property: "arc"
                        from: 1; to: 0
                        duration: Theme.durSettle
                        easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut
                    }
                    CompanionCard {
                        id: card
                        width: win.cardWidth
                        height: implicitHeight
                        property real arc: 0
                        cue: seat.last || ({ pose: "rest", line: "" })
                        moving: seat.here && win.moving && !Idle.battery
                        energy: moving && DictationLive.commanding && !DictationLive.waking ? Math.min(1, DictationLive.level.glow || 0) : 0
                        opacity: win.ready && seat.here ? 1 : 0
                        Behavior on opacity {
                            NumberAnimation { duration: seat.here ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                        }
                        readonly property real flight: win.moving ? Math.max(arc, 1 - opacity) : 0
                        readonly property real drift: win.moving ? Math.max(-1, Math.min(1, (win.perch.x - win.atX) / width)) : 0
                        lean: flight * Theme.kuuLeanFlight + drift * Theme.kuuLeanDrift
                        transformOrigin: Item.BottomRight
                        scale: 1 - flight * Theme.kuuScaleFlight
                        transform: Translate {
                            x: card.flight * Theme.s4
                            y: card.flight * Theme.s5 - Math.sin(Math.abs(card.drift) * Math.PI) * Theme.s3
                        }
                        onScoot: root.moveAside()
                        onDismiss: {
                            if (!win.landed) return;
                            if (KuuLive.on) KuuLive.stop();
                            else if (DictationLive.asking) DictationLive.dismiss();
                            else if (cue.pose === "speak" && root.reply) {
                                Quickshell.execDetached(["sh", "-c", 'command -v shuush >/dev/null 2>&1 && exec shuush wake --cancel "$1"', "sh", String(root.reply.at)]);
                                root.forget();
                            } else if (DictationLive.phase === "do-listening") DictationLive.cancel();
                        }
                    }
                }
            }
        }
    }
}
