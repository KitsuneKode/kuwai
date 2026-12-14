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
    readonly property bool allowed: Settings.voiceCompanion && !DictationLive.hidden && !Saver.away && !Saver.showing && Clipboard.recSince <= 0
    property var reply: null
    FileView {
        path: root.allowed ? DictationLive.dir + "/wake-speaking.json" : ""
        watchChanges: root.allowed
        printErrors: false
        onFileChanged: reload()
        onLoadFailed: root.reply = null
        onLoaded: {
            root.reply = root.allowed ? K.speech(text(), Date.now()) : null;
            if (root.reply) {
                expire.interval = root.reply.left;
                expire.restart();
            }
        }
    }
    Timer { id: expire; onTriggered: root.reply = null }
    onAllowedChanged: if (!allowed) reply = null
    readonly property var cue: allowed ? K.cue(DictationLive.phase, DictationLive.waking, DictationLive.seen, reply) : null
    readonly property var focus: cue ? Hyprland.activeToplevel : null
    readonly property var desktop: cue ? Hyprland.focusedWorkspace : null
    readonly property string output: cue ? Screens.focusedName : ""
    property bool otherSide: false
    function moveAside() { if (cue) otherSide = !otherSide; }
    IpcHandler {
        target: "companion"
        function move(): void { root.moveAside(); }
    }
    onFocusChanged: if (focus) refresh.restart()
    onCueChanged: if (cue) refresh.restart(); else otherSide = false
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
            onHereChanged: sync()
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
                    implicitWidth: Math.min(card.implicitWidth, Theme.screenSize(seat.modelData, "width", card.implicitWidth))
                    implicitHeight: card.implicitHeight
                    property bool ready: false
                    readonly property bool moving: !Theme.reduceMotion
                    readonly property var client: root.focus && root.focus.workspace && root.focus.workspace.monitor
                        && root.focus.workspace.monitor.name === seat.modelData.name ? root.focus.lastIpcObject : null
                    readonly property var perch: K.perch(seat.modelData, client, implicitWidth, implicitHeight, Theme.s4, root.otherSide)
                    property real px: perch.x
                    property real py: perch.y
                    margins.left: Math.round(px)
                    margins.top: Math.round(py)
                    Behavior on px {
                        enabled: win.ready && win.moving && seat.here
                        NumberAnimation { duration: Theme.durSettle; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
                    }
                    Behavior on py {
                        enabled: win.ready && win.moving && seat.here
                        NumberAnimation { duration: Theme.durSettle; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
                    }
                    readonly property bool landed: seat.here && card.opacity > 0.98 && Math.abs(px - perch.x) + Math.abs(py - perch.y) < 1
                    mask: Region {
                        item: win.landed ? card.character : null
                        Region { item: win.landed && card.actions.visible ? card.actions : null }
                    }
                    Component.onCompleted: ready = true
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
                        anchors.fill: parent
                        property real arc: 0
                        cue: seat.last || ({ pose: "rest", line: "" })
                        moving: seat.here && win.moving && !Idle.battery
                        energy: moving && DictationLive.commanding && !DictationLive.waking ? Math.min(1, DictationLive.level.glow || 0) : 0
                        cancellable: DictationLive.phase === "do-listening" || cue.pose === "speak"
                        opacity: win.ready && seat.here ? 1 : 0
                        Behavior on opacity {
                            NumberAnimation { duration: seat.here ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                        }
                        readonly property real flight: win.moving ? Math.max(arc, 1 - opacity) : 0
                        readonly property real drift: win.moving ? Math.max(-1, Math.min(1, (win.perch.x - win.px) / width)) : 0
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
                            if (DictationLive.asking) DictationLive.dismiss();
                            else if (cue.pose === "speak" && root.reply) {
                                Quickshell.execDetached(["shuush", "wake", "--cancel", String(root.reply.at)]);
                                root.reply = null;
                            } else if (DictationLive.phase === "do-listening") DictationLive.cancel();
                        }
                        onReview: {
                            if (!win.landed || !DictationLive.asking) return;
                            if (root.cue.open) DictationLive.confirm(1);
                            else DictationLive.open(seat.modelData.name);
                        }
                    }
                }
            }
        }
    }
}
