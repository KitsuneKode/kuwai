// Where a dictation will land: a thin ring round that window in the take's
// colour (listening, writing and commands, a warning, a private field's dim
// neutral), flashed green once when the words land, then gone. While the mic
// hears you a glow breathes outside it with your voice, the level the pill's
// meter reads (voxtype's audio.sock through VoxtypeHost's bridge; the source
// linked into voxtype's capture stream when this shell isn't hosting); silence
// settles to the plain stroke and nothing redraws. Drawn over the screen on
// the overlay layer, click-through, never touching the window: the border
// used to grow 3 px instead, which re-laid kitty's grid every take. Outside
// the window when there's room, inside its edge when there isn't (maximised,
// fullscreen, against the screen's edge); voxRing.mjs places it.
// It also tells the pill (shuush's KitsuneHud, drawn by VoxtypeHost) how to
// show a take (Settings → Dictation words), the Text size, where the target
// window is and the spring the ring glides on when it moves, in
// $XDG_RUNTIME_DIR/kuwai/voxtype-pill.json, so the pill glides with it; the
// caption shows the words only where neither the field nor the pill does.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import qs.config
import qs.components
import qs.services
import "voxRing.mjs" as VoxRing
import "../../services/dictationLive.mjs" as D

Scope {
    id: root

    property var host: null
    property string variant: "breathe"
    property bool still: Theme.reduceMotion
    readonly property bool taking: Activities.voxBusy && !Saver.away
    readonly property string kind: VoxRing.ringKind(DictationLive.phase, D.tone(DictationLive.phase), DictationLive.privateTake)
    property string shownKind: "listening"
    Component.onCompleted: if (kind !== "") shownKind = kind
    onKindChanged: {
        if (kind !== "") shownKind = kind;
        if (taking) return;
        if (kind === "done") { tail = true; tailHold.restart(); }
        else if (DictationLive.phase !== "") tail = false;
    }
    property bool tail: false
    onTakingChanged: { tail = !taking && (kind !== "" || DictationLive.phase === ""); if (taking) tailHold.stop(); else tailHold.restart(); }
    Timer { id: tailHold; interval: Theme.durSlow; onTriggered: root.tail = false }
    readonly property bool on: taking || tail
    readonly property bool light: Theme.luminance(Theme.themeBg) > 0.5
    readonly property var paint: VoxRing.ringLook(shownKind, { contrast: Theme.contrast, light: light, still: still, hearing: Activities.voxListening })
    readonly property string runtime: Paths.runtime
    property string address: ""
    property var box: null
    property int border: 3
    property int rounding: 25
    readonly property int gap: 3
    readonly property int stroke: 3
    readonly property color tint: shownKind === "private" ? (light ? Theme.inkOnLight : Theme.textPrimary) : Theme.dictation[shownKind]

    FileView {
        id: targetFile
        path: root.runtime + "/voxtype/target_window"
        watchChanges: true; printErrors: false
        onFileChanged: reload()
        onLoaded: { try { root.address = JSON.parse(text() || "{}").address || ""; } catch (e) { root.address = ""; } if (root.on) look.restart(); }
    }
    onOnChanged: { if (on) { targetFile.reload(); look.restart(); } else drawn = null; }
    Connections {
        target: Activities
        function onVoxSinceChanged() { targetFile.reload(); }
    }

    FileView { id: wishFile; path: root.runtime + "/kuwai/voxtype-pill.json"; printErrors: false }
    readonly property string wish: JSON.stringify(VoxRing.pillWish(Settings.dictationPill, Theme.textScale, box, stroke, { tier: Theme.springSlow, still: Theme.reduceMotion }, Theme.dictation, { hide: Notifs.sharing, contrast: Theme.contrast }))
    onWishChanged: wishFile.setText(wish + "\n")
    Timer { interval: 1500; running: true; onTriggered: wishFile.setText(root.wish + "\n") }

    function read(address, clients, monitors, rnd, bsz) {
        if (rnd && rnd.int !== undefined) rounding = rnd.int;
        if (bsz && bsz.int !== undefined) border = bsz.int;
        box = VoxRing.place(address, clients, monitors, { border: border, rounding: rounding, gap: gap, stroke: stroke });
    }
    property var drawn: null
    property Spring gx: Spring { tier: Theme.springSlow }
    property Spring gy: Spring { tier: Theme.springSlow }
    property Spring gw: Spring { tier: Theme.springSlow }
    property Spring gh: Spring { tier: Theme.springSlow }
    onBoxChanged: {
        const b = box;
        if (!b) return;
        const jump = !on || !drawn || drawn.monitor !== b.monitor;
        drawn = b;
        for (const [s, v] of [[gx, b.x], [gy, b.y], [gw, b.w], [gh, b.h]]) { if (jump) s.snap(v); else s.target = v; }
    }
    Timer { id: look; interval: 60; onTriggered: if (root.on && root.address && !where.running) where.running = true }
    Process {
        id: where
        command: ["sh", "-c", 'hyprctl clients -j; printf "\\036"; hyprctl monitors -j; printf "\\036"; hyprctl getoption decoration:rounding -j; printf "\\036"; hyprctl getoption general:border_size -j']
        stdout: StdioCollector {
            onStreamFinished: {
                let parts = [];
                try { parts = text.split("\x1e").map(p => JSON.parse(p)); } catch (e) { root.box = null; return; }
                root.read(root.address, parts[0], parts[1], parts[2], parts[3]);
            }
        }
    }
    // A window moving or the workspace changing while a take is on.
    Connections {
        target: Hyprland
        enabled: root.on
        function onRawEvent(event) {
            if (/^(movewindow|changefloatingmode|fullscreen|workspace|focusedmon|openwindow|closewindow|activelayout|activespecial|moveworkspace|monitorremoved)/.test(event.name)) look.restart();
        }
    }

    readonly property var bridge: host && host.audio && host.audio.running ? host.audio : null
    readonly property bool hearing: on && !!box && Activities.voxListening && paint.breathes
    readonly property var heard: {
        if (!hearing || bridge) return null;
        const s = Activities.voxStreams[0];
        const g = s ? Pipewire.linkGroups.values.find(l => l.target === s && l.source && !l.source.isStream) : null;
        return g ? g.source : Pipewire.defaultAudioSource;
    }
    PwObjectTracker { objects: root.heard ? [root.heard] : [] }
    PwNodePeakMonitor {
        id: voice
        node: root.heard
        enabled: !!root.heard
    }
    property real peak: voice.peak
    property real held: 0
    Connections {
        target: root.bridge
        enabled: root.hearing
        function onFrameReceived(p) { root.held = Math.max(root.held, p); }
    }
    property var level: VoxRing.quiet()
    property vector4d hist0: Qt.vector4d(0, 0, 0, 0)
    property vector4d hist1: Qt.vector4d(0, 0, 0, 0)
    property int ticks: 0
    Timer {
        id: sample
        interval: 40; repeat: true
        running: root.hearing
        onTriggered: {
            const p = root.bridge ? root.held : root.peak;
            root.held = 0;
            root.level = VoxRing.breathe(root.level, p, interval);
            if (root.variant !== "wave" || ++root.ticks % 3) return;
            const h = VoxRing.shift([root.hist0.x, root.hist0.y, root.hist0.z, root.hist0.w], [root.hist1.x, root.hist1.y, root.hist1.z, root.hist1.w], root.level.glow);
            root.hist0 = Qt.vector4d(h.h0[0], h.h0[1], h.h0[2], h.h0[3]);
            root.hist1 = Qt.vector4d(h.h1[0], h.h1[1], h.h1[2], h.h1[3]);
        }
        onRunningChanged: { root.level = VoxRing.quiet(); root.hist0 = Qt.vector4d(0, 0, 0, 0); root.hist1 = Qt.vector4d(0, 0, 0, 0); }
    }
    readonly property string target: on && box ? box.monitor : ""
    property string shownOn: ""
    onTargetChanged: { if (target) { linger.stop(); shownOn = target; } else linger.restart(); }
    Timer { id: linger; interval: Theme.exitMs + 60; onTriggered: root.shownOn = root.target }

    Variants {
        model: Quickshell.screens
        LazyLoader {
            id: slot
            required property ShellScreen modelData
            readonly property bool here: root.on && !!root.box && root.box.monitor === modelData.name
                && !(Island.panel !== "" && Island.screen === modelData.name)
            active: root.shownOn === modelData.name
            PanelWindow {
                id: ringWindow
                screen: slot.modelData
                anchors { top: true; bottom: true; left: true; right: true }
                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.namespace: "kuwai.voxtarget"
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                mask: Region {}
                color: "transparent"

                Item {
                    id: ring
                    readonly property bool wordless: true
                    readonly property real pad: 24
                    readonly property bool shown: slot.here && born
                    property bool born: false
                    Component.onCompleted: born = true
                    x: root.gx.value - pad
                    y: root.gy.value - pad
                    width: root.gw.value + pad * 2
                    height: root.gh.value + pad * 2
                    opacity: shown ? 1 : 0
                    scale: shown || root.still ? 1 : 0.99
                    visible: opacity > 0.01
                    Behavior on opacity { NumberAnimation { duration: ring.shown ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    Behavior on scale { NumberAnimation { duration: ring.shown ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    ShaderEffect {
                        anchors.fill: parent
                        property vector2d size: Qt.vector2d(width, height)
                        property real pad: ring.pad
                        property real radius: root.box ? root.box.radius : 0
                        property real band: root.stroke
                        property real stroke: root.paint.stroke
                        property real inward: root.box && root.box.inside ? 1 : 0
                        property real alpha: root.paint.alpha
                        property real glowMax: root.paint.glowMax
                        property real level: root.paint.breathes ? root.level.glow : 0
                        property real wave: root.variant === "wave" && root.paint.breathes ? 1 : 0
                        property vector4d hist0: root.hist0
                        property vector4d hist1: root.hist1
                        property color tint: root.tint
                        Behavior on tint { ColorAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        fragmentShader: Qt.resolvedUrl("../../shaders/voxring.frag.qsb")
                    }
                }
                Rectangle {
                    id: caption
                    readonly property var win: root.box ? root.box.win : null
                    readonly property bool wanted: slot.here && Activities.voxListening && VoxRing.captionWanted(Settings.dictationPill, Activities.voxInField) && Activities.voxText !== "" && !!win && !Notifs.sharing && !DictationLive.privateTake
                    readonly property bool two: Settings.dictationPill === "status"
                    property bool want: false
                    onWantedChanged: { if (wanted) settle.restart(); else { settle.stop(); want = false; } }
                    Component.onCompleted: if (wanted) settle.restart()
                    Timer { id: settle; interval: Theme.enterMs * 2; onTriggered: { Activities.voxRecheckField(); caption.want = caption.wanted; } }
                    width: two ? Math.min(lines.implicitWidth + Theme.s4 * 2, win ? Math.min(Theme.sp(560), win.w * 0.7) : 0)
                         : Math.min(words.implicitWidth + Theme.s4 * 2, win ? win.w * 0.7 : 0)
                    height: (two ? view.height : words.implicitHeight) + Theme.s2 * 2
                    x: win ? win.x + (win.w - width) / 2 : 0
                    y: win ? Math.min(win.y + win.h - height - Theme.s5, parent.height - Theme.s5 * 4 - height) : 0
                    radius: height / 2
                    color: Qt.rgba(0.07, 0.07, 0.09, 0.88)
                    border.width: 1; border.color: Theme.edge(1)
                    opacity: want ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { NumberAnimation { duration: caption.want ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    Flickable {
                        id: view
                        visible: caption.two
                        interactive: false
                        x: Theme.s4; y: Theme.s2
                        width: caption.width - Theme.s4 * 2
                        readonly property real lineH: lines.lineCount > 0 ? lines.contentHeight / lines.lineCount : 0
                        height: Math.min(lines.contentHeight, lineH * 2)
                        contentWidth: width
                        contentHeight: lines.contentHeight
                        contentY: Math.max(0, contentHeight - height)
                        clip: true
                        Label {
                            id: lines
                            width: view.width
                            wrapMode: Text.WordWrap
                            text: Activities.voxText
                            size: Theme.tCallout
                            color: Theme.textPrimary
                        }
                    }
                    Rectangle {
                        x: view.x; y: view.y
                        width: view.width
                        height: view.lineH * 0.6
                        visible: caption.two && lines.lineCount > 2
                        gradient: Gradient {
                            GradientStop { position: 0; color: caption.color }
                            GradientStop { position: 1; color: Qt.alpha(caption.color, 0) }
                        }
                    }
                    Label {
                        id: words
                        visible: !caption.two
                        anchors.centerIn: parent
                        width: Math.max(0, Math.min(implicitWidth, caption.width - Theme.s4 * 2))
                        elide: Text.ElideLeft
                        text: Activities.voxText
                        size: Theme.tCallout
                        color: Theme.textPrimary
                    }
                }
            }
        }
    }
}
