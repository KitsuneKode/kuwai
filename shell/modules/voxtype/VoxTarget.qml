// Where the words will go: a thin ring round the take's window in the theme's
// accent for dictation, its analogous companion for a command (a slower breath
// and one sweep as it starts), yellow when the mic is too quiet, a dim neutral
// for a private field, green once when the words land. On the charger a glow
// flows with the voice the pill's meter hears; on battery it only brightens. A
// tag with the app's name sits at its top-right corner, outside the window,
// clear of other windows, the notch and the pill (voxRing.mjs places both).
// Overlay layer, click-through, never touching the window. voxtype-pill.json
// tells the pill the style, Text size, window, its seat (above the focused
// field, on the bottom seam, or under the island), tag and spring; the pill's
// voxtype-pill-seat.json, when it writes one, cuts the ring under it. The
// caption shows words only where neither the field nor the pill does.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import qs.config
import qs.components
import qs.services
import "."
import "../../services/voxRing.mjs" as VoxRing
import "../../services/dictationLive.mjs" as D
import "../../services/stacking.mjs" as Stacking

Scope {
    id: root

    property var host: null
    property var kuu: null
    property string variant: "aurora"
    property string targetStyle: Settings.dictationTarget
    readonly property bool targetVisible: targetStyle !== "off"
    readonly property bool edgeGlow: targetStyle === "edge-glow"
    property string edgeStyle: Settings.dictationEdgeStyle
    property bool still: Theme.reduceMotion
    property bool battery: Idle.battery
    readonly property bool taking: Activities.voxBusy && !Saver.away
    readonly property string kind: VoxRing.targetKind(targetStyle, DictationLive.phase, D.tone(DictationLive.phase), DictationLive.privateTake)
    property string shownKind: "listening"
    Component.onCompleted: if (kind !== "") shownKind = kind
    onKindChanged: {
        if (kind !== "") shownKind = kind;
        if (taking) return;
        if (kind === "done" || kind === "failed") { tail = true; tailHold.restart(); }
        else if (DictationLive.phase !== "") tail = false;
    }
    property bool tail: false
    onTakingChanged: { if (taking) begin(); tail = !taking && (kind !== "" || DictationLive.phase === ""); if (taking) tailHold.stop(); else tailHold.restart(); }
    Timer { id: tailHold; interval: Theme.durSlow; onTriggered: if (!DictationLive.staged) root.tail = false }
    readonly property bool on: taking || tail
    readonly property bool light: Theme.luminance(Theme.themeBg) > 0.5
    readonly property var ringPaint: VoxRing.ringLook(shownKind, { contrast: Theme.contrast, light: light, still: still, hearing: Activities.voxListening, battery: battery })
    readonly property var edgePaint: VoxRing.edgeLook(shownKind, { contrast: Theme.contrast, light: light, still: still, hearing: Activities.voxListening, battery: battery })
    readonly property var paint: edgeGlow ? edgePaint : ringPaint
    property real sweep: 1
    readonly property bool commandLive: on && targetVisible && shownKind === "command"
    onCommandLiveChanged: { if (commandLive && paint.sweep) sweepRun.restart(); else if (!commandLive) { sweepRun.stop(); sweep = 1; } }
    NumberAnimation { id: sweepRun; target: root; property: "sweep"; from: 0; to: 1; duration: Theme.durGentle; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
    readonly property bool edgeSweep: edgeGlow && on && !!box && shownKind === "writing" && edgePaint.sweep
    readonly property string runtime: Paths.runtime
    property string address: ""
    property var box: null
    readonly property int border: Theme.hyprBorder
    readonly property int rounding: Theme.hyprRounding
    readonly property int gap: 3
    readonly property int stroke: 3
    readonly property var tints: VoxRing.edgeTints(Theme.dictationGlow[VoxRing.RING_TONE[shownKind]], shownKind, light)
    readonly property color tint: tints.tint
    readonly property color tint2: tints.tint2
    readonly property color tint3: tints.tint3
    readonly property var mix: VoxRing.variantMix(variant, ringPaint)
    readonly property var ribbonAt: VoxRing.ribbonPlace(box, seat)
    readonly property var edgeFrame: edgeGlow && box ? VoxRing.edgeFrame(box, obstacles, { border: border, rounding: rounding }) : null
    readonly property real edgeSweepAt: edgeSweep ? flow.sweep : edgePaint.sweep && shownKind === "command" ? sweep : 1
    property real drift: 0

    property var island: null
    FileView {
        path: root.runtime + "/kuwai/island.json"
        watchChanges: true; printErrors: false
        onFileChanged: reload()
        onLoaded: { try { root.island = JSON.parse(text() || "{}"); } catch (e) { root.island = null; } }
    }
    property var seatRead: null
    property var seat: seatRead
    FileView {
        id: seatFile
        path: root.runtime + "/kuwai/voxtype-pill-seat.json"
        watchChanges: true; printErrors: false
        onFileChanged: reload()
        onLoaded: { try { root.seatRead = JSON.parse(text() || "null"); } catch (e) { root.seatRead = null; } }
        onLoadFailed: root.seatRead = null
    }
    property var obstacles: []
    property size tagSize: Qt.size(0, 0)
    readonly property var notch: box ? VoxRing.notchRect(island, box.monitor, box.screen) : null
    readonly property var pillAt: box ? VoxRing.pillRect(seat, box.monitor, notch, box.screen) : null
    readonly property var pillHole: pillAt && pillAt.seated ? Stacking.padded(pillAt, Theme.s2) : null
    readonly property var islandHole: box ? Stacking.padded(Island.filmHoles[box.monitor], Theme.s2) : null
    readonly property bool tagWanted: on && targetVisible && !edgeGlow && !!box && !DictationLive.hidden && DictationLive.app !== "" && shownKind !== "private"
    readonly property var tagAt: tagWanted ? VoxRing.tagSpot(box, stroke, { w: tagSize.width, h: tagSize.height }, obstacles.concat([notch, pillAt]), Theme.s2) : null

    property string cls: ""
    FileView {
        id: targetFile
        path: root.runtime + "/voxtype/target_window"
        watchChanges: true; printErrors: false
        onFileChanged: reload()
        onLoaded: {
            let t = {};
            try { t = JSON.parse(text() || "{}") || {}; } catch (e) { t = {}; }
            root.address = String(t.address || "");
            root.cls = String(t.class || "");
            if (!root.address) root.box = null;
            root.lookNow();
        }
    }
    property real takeAt: 0
    property bool fresh: false
    property real askedAt: 0
    function begin() { fresh = false; seeking.restart(); fieldWait.restart(); takeAt = Date.now(); fieldFile.reload(); targetFile.reload(); }
    onOnChanged: if (!on) { drawn = null; DictationLive.seatScreen = ""; }
    Connections {
        target: Activities
        function onVoxSinceChanged() { targetFile.reload(); }
    }
    property var fieldRead: null
    FileView {
        id: fieldFile
        path: root.runtime + "/voxtype/field_box.json"
        watchChanges: true; printErrors: false
        onFileChanged: reload()
        onLoaded: { try { root.fieldRead = JSON.parse(text() || "null"); } catch (e) { root.fieldRead = null; } }
        onLoadFailed: root.fieldRead = null
    }
    Timer { id: seeking; interval: VoxRing.SEEK_MS }
    Timer { id: fieldWait; interval: VoxRing.FIELD_WAIT_MS; onTriggered: fieldFile.reload() }
    Timer { interval: VoxRing.FIELD_POLL_MS; repeat: true; running: fieldWait.running && root.waiting; onTriggered: fieldFile.reload() }
    readonly property var field: on && box ? VoxRing.fieldBox(box, fieldRead, cls, Activities.voxInField ? Activities.voxChars : 0) : null
    readonly property string seatNow: VoxRing.pillSeat(box, field, { h: VoxRing.PILL_LINE_H * Theme.textScale, gap: Theme.s2 })
    readonly property string seatAt: VoxRing.seatKey(box, field)
    property string seatHeld: ""
    property string seatHeldAt: ""
    onSeatAtChanged: { seatHeldAt = seatAt; seatHeld = seatNow; }
    readonly property string seatKind: seatHeldAt === seatAt && seatHeld !== "" ? seatHeld : seatNow
    readonly property bool waiting: on && ((seeking.running && !fresh) || (fieldWait.running && VoxRing.fieldWait(box, fieldRead, cls, 0)))

    FileView { id: wishFile; path: root.runtime + "/kuwai/voxtype-pill.json"; blockWrites: true; atomicWrites: true; printErrors: false }
    readonly property var skin: ({ fill: String(Theme.satelliteFill), ink: String(Theme.textPrimary), edge: String(Theme.edge(Theme.contrast ? 3 : 0)) })
    readonly property string wish: JSON.stringify(VoxRing.pillWish(Settings.dictationPill, Theme.textScale, box, stroke, { tier: Theme.springSlow, still: Theme.reduceMotion }, Theme.dictation, { hide: Notifs.sharing, contrast: Theme.contrast, skin: skin, tag: tagAt ? Object.assign({ monitor: box.monitor }, tagAt) : null }, { under: VoxRing.under(Island.reaches, Theme.s2), away: on && address !== "", at: takeAt, kind: seatKind, field: seatKind === "field" ? field : null, wait: waiting, kuu: kuu }))
    readonly property bool wishActive: on || DictationLive.onStage || Activities.voxActive || (!!kuu && kuu.state !== "gone")
    property string writtenWish: ""
    property string writtenIdleKey: ""
    readonly property string idleWishKey: JSON.stringify([Settings.dictationPill, Theme.textScale, Theme.reduceMotion, Notifs.sharing, Theme.contrast, Theme.dictation, skin, kuu ? kuu.seq : 0])
    function flushWish(force) {
        if (!force && !wishActive && writtenWish !== "" && idleWishKey === writtenIdleKey) return;
        if (!force && wish === writtenWish) return;
        writtenWish = wish;
        writtenIdleKey = idleWishKey;
        wishFile.setText(wish + "\n");
    }
    onWishChanged: Qt.callLater(flushWish, false)
    onWishActiveChanged: if (wishActive || writtenWish !== "") Qt.callLater(flushWish, true)
    onIdleWishKeyChanged: Qt.callLater(flushWish, false)
    Timer { interval: 1500; running: true; onTriggered: root.flushWish(true) }

    function read(address, clients, monitors) {
        box = VoxRing.place(address, clients, monitors, { border: border, rounding: rounding, gap: gap, stroke: stroke });
        obstacles = box ? VoxRing.others(address, clients, monitors, box.monitor) : [];
        fresh = true;
    }
    property var drawn: null
    property Spring gx: Spring { tier: Theme.springModerate; epsilon: 0.25 }
    property Spring gy: Spring { tier: Theme.springModerate; epsilon: 0.25 }
    property Spring gw: Spring { tier: Theme.springModerate; epsilon: 0.25 }
    property Spring gh: Spring { tier: Theme.springModerate; epsilon: 0.25 }
    onBoxChanged: {
        const b = box;
        DictationLive.seatScreen = on && b ? b.monitor : "";
        if (!b) return;
        const jump = !on || !drawn || drawn.monitor !== b.monitor;
        drawn = b;
        for (const [s, v] of [[gx, b.x], [gy, b.y], [gw, b.w], [gh, b.h]]) { if (jump) s.snap(v); else s.target = v; }
    }
    Timer { id: look; interval: VoxRing.LOOK_MS; onTriggered: root.lookNow() }
    Timer { id: settleRead; interval: VoxRing.LOOK_MS; onTriggered: root.readNow() }
    function lookNow() {
        if (!on || !address) return;
        askedAt = Date.now();
        Hyprland.refreshMonitors();
        Hyprland.refreshToplevels();
        settleRead.restart();
    }
    function readNow() {
        if (!on || !address) return;
        const mine = askedAt >= takeAt;
        read(address, VoxRing.ipcObjects(Hyprland.toplevels.values), VoxRing.ipcObjects(Hyprland.monitors.values));
        fresh = mine;
    }
    readonly property var targetTop: on && address ? Hyprland.toplevels.values.find(t => D.sameWindow(t.address, address)) || null : null
    Connections {
        target: root.targetTop
        enabled: root.on
        function onLastIpcObjectChanged() { settleRead.restart(); }
    }
    Connections {
        target: Theme
        function onHyprRoundingChanged() { if (root.on) root.readNow(); }
        function onHyprBorderChanged() { if (root.on) root.readNow(); }
    }
    // A window moving or the workspace changing while a take is on.
    Connections {
        target: Hyprland
        enabled: root.on
        function onRawEvent(event) {
            if (/^(movewindow|changefloatingmode|fullscreen|workspace|focusedmon|openwindow|closewindow|activelayout|activespecial|moveworkspace|monitorremoved|activewindowv2)/.test(event.name)) look.restart();
        }
    }

    readonly property var bridge: host && host.audio && host.audio.running ? host.audio : null
    readonly property bool hearing: on && targetVisible && !!box && Activities.voxListening && paint.breathes
    readonly property var heard: {
        if (!hearing || bridge) return null;
        return DictationLive.heardFrom(Activities.voxStreams[0]);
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
        interval: root.paint.tickMs; repeat: true
        running: root.hearing
        onTriggered: {
            const p = root.bridge ? root.held : root.peak;
            root.held = 0;
            root.level = VoxRing.breathe(root.level, p, interval, root.paint.attackMs, root.paint.releaseMs);
            if (root.mix.spectrum) root.drift = VoxRing.drift(root.drift, root.level.glow, interval);
            const everyTick = root.edgeGlow && root.edgePaint.wave;
            if (!(root.edgeGlow ? root.edgePaint.wave : root.mix.wave || root.mix.ribbon) || (!everyTick && ++root.ticks % 3)) return;
            const h = VoxRing.shift([root.hist0.x, root.hist0.y, root.hist0.z, root.hist0.w], [root.hist1.x, root.hist1.y, root.hist1.z, root.hist1.w], root.level.glow);
            root.hist0 = Qt.vector4d(h.h0[0], h.h0[1], h.h0[2], h.h0[3]);
            root.hist1 = Qt.vector4d(h.h1[0], h.h1[1], h.h1[2], h.h1[3]);
            if (everyTick) root.flow = VoxRing.pushed(root.flow);
        }
        onRunningChanged: { root.level = VoxRing.quiet(); root.hist0 = Qt.vector4d(0, 0, 0, 0); root.hist1 = Qt.vector4d(0, 0, 0, 0); }
    }
    property var flow: VoxRing.calm()
    FrameAnimation {
        id: flowClock
        property real accumMs: 0
        running: (root.hearing || root.edgeSweep) && !root.still && root.edgeGlow && !root.battery
        onTriggered: {
            accumMs += frameTime * 1000;
            if (accumMs < Theme.saverFrameMs / 2) return;
            const dt = accumMs;
            accumMs = 0;
            root.flow = VoxRing.flowStep(root.flow, root.hearing ? root.level.glow : 0, dt, { tickMs: root.paint.tickMs, sweepMs: Theme.shimmerMs, sweeping: root.edgeSweep });
        }
        onRunningChanged: root.flow = VoxRing.calm()
    }
    readonly property real glowNow: flowClock.running ? flow.level : level.glow
    readonly property bool captionPossible: Activities.voxListening && VoxRing.captionWanted(Settings.dictationPill, Activities.voxInField) && Activities.voxText !== "" && !Notifs.sharing && !DictationLive.privateTake
    readonly property string target: on && fresh && box && (targetVisible || captionPossible) ? box.monitor : ""
    property string shownOn: ""
    onTargetChanged: { if (target) { linger.stop(); shownOn = target; } else linger.restart(); }
    Timer { id: linger; interval: Theme.exitMs + 60; onTriggered: root.shownOn = root.target }

    Variants {
        model: Quickshell.screens
        LazyLoader {
            id: slot
            required property ShellScreen modelData
            readonly property string screenName: modelData ? modelData.name : ""
            readonly property bool here: root.on && root.fresh && !!root.box && screenName !== "" && root.box.monitor === screenName
                && !Stacking.ringAside({ panel: Island.panel !== "" && Island.screen === screenName, center: Notifs.centerOpen && !Island.hostsCenter && Notifs.centerScreen === screenName })
            readonly property bool wanted: screenName !== "" && root.shownOn === screenName
            property bool used: false
            onWantedChanged: if (wanted) used = true
            active: wanted || used
            PanelWindow {
                id: ringWindow
                screen: slot.modelData
                property string boundScreen: ""
                visible: slot.wanted
                onVisibleChanged: {
                    const n = slot.screenName || boundScreen;
                    if (n) { boundScreen = n; Island.setVoxDrawn("ring", n, visible); }
                }
                Component.onCompleted: {
                    boundScreen = slot.screenName;
                    if (boundScreen) Island.setVoxDrawn("ring", boundScreen, visible);
                }
                Component.onDestruction: if (boundScreen) Island.setVoxDrawn("ring", boundScreen, false)
                anchors { top: true; bottom: true; left: true; right: true }
                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.layer: Island.voxLayer(slot.modelData)
                WlrLayershell.namespace: "kuwai.voxtarget"
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                mask: Region {}
                color: "transparent"

                Item {
                    id: ring
                    readonly property bool wordless: true
                    readonly property real pad: 24
                    readonly property bool shown: slot.here && root.targetVisible && !root.edgeGlow && born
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
                        visible: ring.visible
                        property vector2d size: Qt.vector2d(width, height)
                        property real pad: ring.pad
                        property real radius: root.box ? root.box.radius : 0
                        property real band: root.stroke
                        property real stroke: root.ringPaint.stroke
                        property real inward: root.box && root.box.inside ? 1 : 0
                        property real alpha: root.ringPaint.alpha
                        property real glowMax: root.ringPaint.glowMax
                        property real level: root.ringPaint.breathes ? root.level.glow : 0
                        property real wave: root.mix.wave
                        property real ribbon: root.mix.ribbon
                        property real spectrum: root.mix.spectrum
                        property real aurora: root.mix.aurora
                        property real drift: root.drift
                        property vector4d ribbonAt: Qt.vector4d(root.ribbonAt.dx, root.ribbonAt.top ? 1 : 0, 0, 0)
                        property real pulse: root.ringPaint.pulse
                        property real sweep: root.ringPaint.sweep ? root.sweep : 1
                        property vector4d hole: root.pillHole ? Qt.vector4d(root.pillHole.x - ring.x, root.pillHole.y - ring.y, root.pillHole.w, root.pillHole.h) : Qt.vector4d(-1, -1, 0, 0)
                        property vector4d hole2: root.islandHole ? Qt.vector4d(root.islandHole.x - ring.x, root.islandHole.y - ring.y, root.islandHole.w, root.islandHole.h) : Qt.vector4d(-1, -1, 0, 0)
                        property vector4d hist0: root.hist0
                        property vector4d hist1: root.hist1
                        property color tint: root.tint
                        Behavior on tint { ColorAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        property color tint2: root.tint2
                        Behavior on tint2 { ColorAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        fragmentShader: Qt.resolvedUrl("../../shaders/voxring.frag.qsb")
                    }
                }
                VoxEdgeGlow {
                    box: root.box
                    frame: root.edgeFrame
                    shown: slot.here && root.edgeGlow && ring.born
                    look: root.edgeStyle
                    gx: root.gx.value
                    gy: root.gy.value
                    gw: root.gw.value
                    gh: root.gh.value
                    paint: root.edgePaint
                    level: root.glowNow
                    crest: root.flow.crest
                    hist0: root.hist0
                    hist1: root.hist1
                    phase: root.flow.phase
                    orbit: root.flow.orbit
                    glide: root.flow.glide
                    source: root.ribbonAt
                    sweep: root.edgeSweepAt
                    light: root.light
                    tint: root.tint
                    tint2: root.tint2
                    tint3: root.tint3
                    hole: root.pillHole
                    hole2: root.islandHole
                }
                Rectangle {
                    id: tag
                    readonly property var at: root.tagAt
                    readonly property bool shown: ring.shown && !!at
                    Binding { target: root; property: "tagSize"; value: Qt.size(tag.implicitWidth, tag.implicitHeight); when: slot.here }
                    implicitWidth: row.implicitWidth + Theme.s2 * 2
                    implicitHeight: row.implicitHeight + Theme.s1 * 2
                    width: implicitWidth; height: implicitHeight
                    x: at && root.box ? root.gx.value + at.x - root.box.x : 0
                    y: at && root.box ? root.gy.value + at.y - root.box.y : 0
                    radius: height / 2
                    color: Theme.glassTintElevated
                    border.width: 1; border.color: Theme.edge(1)
                    opacity: shown ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { NumberAnimation { duration: tag.shown ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    Row {
                        id: row
                        anchors.centerIn: parent
                        spacing: Theme.s1
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.s2; height: width; radius: width / 2
                            color: root.tint
                            visible: !face.visible
                        }
                        Image {
                            id: face
                            anchors.verticalCenter: parent.verticalCenter
                            source: root.tagWanted ? NotifAdapters.iconForApp(DictationLive.app) : ""
                            width: Theme.sp(Theme.glyphS); height: width
                            sourceSize: Qt.size(width * 2, height * 2)
                            asynchronous: true
                            visible: status === Image.Ready
                        }
                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, Theme.sp(Theme.tagMaxW))
                            elide: Text.ElideRight
                            text: DictationLive.app
                            size: Theme.tFootnote
                            color: Theme.textPrimary
                        }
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
                    color: Theme.sheet(Qt.rgba(0.07, 0.07, 0.09, 0.88), 0.97)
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
