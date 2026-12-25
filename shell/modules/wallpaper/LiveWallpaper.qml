// Live wallpaper. bin/kuwai-livewall picks it:
// Super+Ctrl+W on/off, Super+Ctrl+Shift+W the next one. It writes the path to
// ~/.local/state/live-wallpaper/last (empty: off) and keeps `enabled` there.
//
// Off: nothing exists (no decoder, no layer); the static wallpaper (awww)
// is all there is. On: one muted, looping player per screen over it, fading
// in once frames arrive and out to transparent when it stops.
//
// A covered screen or battery policy pauses playback and keeps the last frame.
// The lock screen, screensaver and powered-off displays release the players.
//
// Who plays: mpv, when mpvpaper is installed (`kuwai-livewall can-play`):
// one mpvpaper per screen, which this file starts, pauses and stops through
// `kuwai-livewall out-play|out-pause|out-stop`. The decisions stay here. The
// shell's own player (QtMultimedia, a PanelWindow per screen) is the fallback.
// Measured 2026-11-18, a 1440p loop on two screens: ~1 GB and 24 % CPU inside
// the shell, against ~280 MB and 7 % a screen for mpv with hardware decoding,
// outside it.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.UPower
import qs.config
import qs.services
import "../../services/drawnWalls.mjs" as Drawn

Scope {
    id: root

    readonly property string stateDir: Paths.stateHome
    readonly property string picked: LiveWallState.globalPath
        || Quickshell.screens.map(screen => LiveWallState.forOutput(screen.name).path).find(path => !!path)
        || ""
    readonly property bool selected: Quickshell.screens.some(screen => {
        const choice = LiveWallState.forOutput(screen.name);
        return choice.mode === "pond" || choice.mode === "shader" || !!choice.path;
    })
    property bool locked: false

    // The lock screen's flag (modules/lock): present while locked.
    FileView {
        path: Paths.lockFlag
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.locked = true
        onLoadFailed: root.locked = false
    }

    readonly property bool obscured: root.locked || Saver.locked || Saver.screensOff || Saver.showing
    readonly property bool batteryOk: !UPower.onBattery || Settings.liveOnBattery
    onSelectedChanged: if (selected) Saver.probeDpms()

    // Union of the visible rectangles. Adding each window's area counted
    // overlaps twice, so two stacked windows could pause the video while most
    // of the desktop was still showing.
    function unionArea(rects) {
        if (!rects.length) return 0;
        const xs = [];
        for (let i = 0; i < rects.length; i++) xs.push(rects[i].x0, rects[i].x1);
        xs.sort((a, b) => a - b);
        let area = 0;
        for (let i = 0; i < xs.length - 1; i++) {
            const xL = xs[i], xR = xs[i + 1];
            if (xR <= xL) continue;
            const spans = [];
            for (let j = 0; j < rects.length; j++) {
                const r = rects[j];
                if (r.x0 < xR && r.x1 > xL) spans.push(r);
            }
            spans.sort((a, b) => a.y0 - b.y0 || a.y1 - b.y1);
            let yCursor = -Infinity;
            for (let j = 0; j < spans.length; j++) {
                const y0 = Math.max(spans[j].y0, yCursor);
                if (spans[j].y1 > y0) {
                    area += (xR - xL) * (spans[j].y1 - y0);
                    yCursor = spans[j].y1;
                }
            }
        }
        return area;
    }

    Timer {
        id: hyprRefresh
        interval: 250
        onTriggered: { Hyprland.refreshWorkspaces(); Hyprland.refreshToplevels(); }
    }
    Connections {
        target: Hyprland
        enabled: root.selected
        function onRawEvent(e) {
            if (e.name === "fullscreen" || e.name === "workspace" || e.name === "workspacev2") Hyprland.refreshWorkspaces();
            if (["openwindow", "closewindow", "movewindow", "movewindowv2", "changefloatingmode", "fullscreen", "workspacev2"].indexOf(e.name) >= 0) hyprRefresh.restart();
        }
    }

    Variants {
        model: root.selected ? Quickshell.screens : []
        Scope {
            id: slot
            required property ShellScreen modelData

            readonly property var selection: LiveWallState.forOutput(slot.modelData.name)
            readonly property bool shaderMode: selection.mode === "shader"
            readonly property string shaderName: !shaderMode ? "" : selection.path === "tide" ? "tide" : "rain"
            readonly property string path: shaderMode || selection.mode === "pond" ? "" : selection.path || ""
            property string video: ""
            onPathChanged: resolve()
            Component.onCompleted: { boundScreen = slot.modelData ? slot.modelData.name : ""; resolve(); syncPondProc(); }

            function resolve() {
                if (path === "") { video = ""; return; }
                if (playable.running) return;
                playable.asked = path;
                playable.command = [Paths.bin + "/kuwai-livewall", "playable", path];
                playable.running = true;
            }

            Connections { target: LiveWallState; function onRefreshClips() { slot.resolve(); } }
            Process {
                id: playable
                property string asked: ""
                stdout: StdioCollector {
                    onStreamFinished: if (playable.asked === slot.path) slot.video = text.trim() || slot.path
                }
                onExited: code => {
                    if (asked !== slot.path) slot.resolve();
                    else if (code !== 0) slot.video = slot.path;
                }
            }

            // ── What this screen should do: play, pause (keep the frame) or stop ──
            readonly property var mon: Hyprland.monitorFor(slot.modelData)
            readonly property var ws: mon ? mon.activeWorkspace : null
            readonly property bool fullscreen: !!ws && ws.hasFullscreen
            // Mostly behind windows: decoding a video for the gaps between
            // them costs a core for nothing. Plays on an empty or sparse
            // desktop; pauses (the frame stays) once windows cover ~85%.
            readonly property real coverage: {
                if (!ws || !(slot.hasVideo || slot.interactive || slot.shaderMode)) return 0;
                const W = Theme.screenSize(slot.modelData, "width", 0), H = Theme.screenSize(slot.modelData, "height", 0);
                const mx = mon && mon.lastIpcObject ? mon.lastIpcObject.x : 0, my = mon && mon.lastIpcObject ? mon.lastIpcObject.y : 0;
                const rects = [];
                for (const t of Hyprland.toplevels.values) {
                    if (!t.workspace || t.workspace !== ws || !t.lastIpcObject) continue;
                    const o = t.lastIpcObject;
                    if (!o.size || !o.at || o.hidden) continue;
                    const x0 = Math.max(0, o.at[0] - mx), y0 = Math.max(0, o.at[1] - my);
                    const x1 = Math.min(W, o.at[0] - mx + o.size[0]), y1 = Math.min(H, o.at[1] - my + o.size[1]);
                    if (x1 > x0 && y1 > y0) rects.push({ x0: x0, y0: y0, x1: x1, y1: y1 });
                }
                return W > 0 && H > 0 ? Math.min(1, root.unionArea(rects) / (W * H)) : 0;
            }
            readonly property bool covered: fullscreen || coverage >= 0.85
            readonly property bool glassUp: Island.panel !== "" && (Island.screen === "" || Island.screen === slot.modelData.name)
            readonly property bool dpmsOff: Saver.isOutputOff(slot.modelData.name) || !!(mon && mon.lastIpcObject && (mon.lastIpcObject.dpmsStatus === false || mon.lastIpcObject.disabled))
            readonly property bool slotObscured: root.obscured || dpmsOff
            property bool interactiveFailed: false
            property bool pondReady: false
            property bool pondStarted: false
            property bool pondSleeping: false
            property bool pondStopping: false
            property bool pondStillReady: false
            readonly property bool interactive: selection.mode === "pond"
            readonly property bool pondEligible: interactive && !Theme.reduceMotion && !slotObscured && root.batteryOk && !WallFx.liveHeld
            readonly property bool useInteractive: interactive && !interactiveFailed && !Theme.reduceMotion
            readonly property bool pondWanted: pondEligible && !interactiveFailed
            readonly property bool pondPaused: covered || glassUp
            readonly property bool wantInteractive: pondWanted && (pondStarted || !pondPaused)
            function syncPondProc() {
                if (wantInteractive) {
                    if (!pondProc.running && !pondStopping) pondProc.running = true;
                } else if (pondProc.running) {
                    pondStopping = true;
                    pondProc.running = false;
                }
            }
            onPondEligibleChanged: if (!pondEligible) {
                if (pondProc.running) pondStopping = true;
                interactiveFailed = false; pondReady = false; pondStarted = false; pondSleeping = false;
                pondRetry.stop(); pondSleep.stop(); pondSleepStop.stop();
                syncPondProc();
            }
            onPondWantedChanged: if (!pondWanted) {
                if (pondProc.running) pondStopping = true;
                pondReady = false; pondStarted = false; pondSleeping = false;
                pondSleep.stop(); pondSleepStop.stop();
            }
            onWantInteractiveChanged: syncPondProc()
            onPondPausedChanged: {
                if (!pondPaused) {
                    pondSleeping = false;
                    pondSleepStop.stop();
                    if (pondWanted) pondStarted = true;
                }
                syncPondPause();
            }
            onPondReadyChanged: syncPondPause()
            readonly property int pondFps: Settings.pondFps
            onPondFpsChanged: if (pondProc.running) pondProc.write("fps " + pondFps + "\n")
            onPondStillReadyChanged: if (pondStillReady && pondSleeping) finishPondSleep()
            function syncPondPause() {
                if (!pondProc.running || !pondReady) return;
                pondProc.write(pondPaused ? "pause\n" : "resume\n");
            }
            function beginPondSleep() {
                if (!pondWanted || !pondPaused || !pondStarted || !pondReady) return;
                pondSleeping = true;
                if (pondStillReady) finishPondSleep();
                else pondSleepStop.restart();
            }
            function finishPondSleep() {
                if (!pondSleeping || !pondPaused) return;
                pondSleepStop.stop();
                if (pondProc.running) pondStopping = true;
                pondStarted = false;
                pondReady = false;
                pondSleeping = false;
            }
            function handlePondExited() {
                const intentional = pondStopping;
                pondStopping = false;
                pondReady = false;
                pondSleeping = false;
                pondSleepStop.stop();
                if (!intentional && wantInteractive) {
                    interactiveFailed = true;
                    pondStarted = false;
                    pondRetry.restart();
                } else if (wantInteractive) {
                    Qt.callLater(() => { if (slot) slot.syncPondProc(); });
                }
            }
            Timer { id: pondRetry; interval: 10000; onTriggered: { slot.interactiveFailed = false; slot.syncPondProc(); } }
            Timer {
                id: pondSleep
                interval: 600000
                running: slot.pondWanted && slot.pondPaused && slot.pondStarted && slot.pondReady && !slot.pondSleeping
                onTriggered: slot.beginPondSleep()
            }
            Timer {
                id: pondSleepStop
                interval: 500
                onTriggered: slot.finishPondSleep()
            }
            Process {
                id: pondProc
                stdinEnabled: true
                command: ["setpriv", "--pdeathsig", "TERM", "--", Paths.bin + "/kuwai-wall", "pond-surface", slot.modelData.name]
                onStarted: { slot.pondStopping = false; slot.pondStarted = true; write("fps " + slot.pondFps + "\n"); if (slot.pondPaused) write("pause\n"); }
                stdout: SplitParser {
                    onRead: line => { if (line.indexOf("Kuwai pond ready") >= 0) slot.pondReady = true; }
                }
                onExited: slot.handlePondExited()
            }
            readonly property bool hasVideo: slot.video !== "" && !useInteractive && !shaderMode
            readonly property bool shaderRunning: shaderMode && !covered && !glassUp && root.batteryOk && !Theme.reduceMotion && !WallFx.liveHeld
            readonly property bool shouldPlay: hasVideo && !covered && !glassUp && !slotObscured && root.batteryOk
            property bool released: !shouldPlay
            onShouldPlayChanged: if (shouldPlay) released = false
            onSlotObscuredChanged: if (slotObscured) released = true
            Timer {
                id: coverRelease
                interval: 10000
                running: slot.hasVideo && !slot.slotObscured && !slot.shouldPlay && !slot.released && !slot.glassUp
                onTriggered: slot.released = true
            }
            readonly property string want: !hasVideo || slot.slotObscured || (slot.released && !shouldPlay) ? "stop" : shouldPlay && !WallFx.liveHeld ? "play" : "pause"

            // ── mpv plays it: the latest decision, one command at a time ──
            property string sent: ""                 // "play FILE", "pause FILE", "stop": what mpv was last told
            property string boundScreen: ""
            property string frozenPath: ""
            readonly property bool showStill: slot.hasVideo && !slot.slotObscured && frozenPath !== "" && (LiveWallState.viaMpv || (slot.released && !slot.shouldPlay)) && (slot.want === "pause" || (slot.want === "stop" && slot.released) || (slot.want === "play" && LiveWallState.viaMpv && slot.sent !== "play " + slot.video))
            function parseFrozen(text) {
                const name = slot.modelData ? slot.modelData.name : slot.boundScreen;
                if (!name || ctl.video !== slot.video || slot.video === "") return;
                for (const l of String(text || "").split("\n")) {
                    const m = l.match(/^(\S+) (\/.+)$/);
                    if (m && m[1] === name) slot.frozenPath = m[2];
                }
            }
            function drive() {
                if (!LiveWallState.viaMpv) return;
                const name = slot.modelData ? slot.modelData.name : slot.boundScreen;
                if (!name) return;
                slot.boundScreen = name;
                const next = slot.want === "stop" ? "stop" : slot.want + " " + slot.video;
                if (next === slot.sent && !ctl.running) return;
                if (ctl.running) { ctl.again = true; return; }
                const bin = Paths.bin + "/kuwai-livewall";
                ctl.command = slot.want === "stop" ? [bin, "out-stop", name]
                            : slot.want === "play" ? [bin, "out-play", name, slot.video]
                            : [bin, "out-play", name, slot.video, "paused"];
                ctl.wanted = next;
                ctl.video = slot.video;
                ctl.running = true;
            }
            onWantChanged: drive()
            Connections { target: WallFx; function onPhaseChanged() { if (WallFx.phase === "") { slot.sent = ""; slot.drive(); } } }
            onVideoChanged: { slot.frozenPath = ""; slot.drive(); }
            Connections { target: LiveWallState; function onViaMpvChanged() { slot.drive(); } }
            Process {
                id: ctl
                property string wanted: ""
                property string video: ""
                property bool again: false
                stdout: StdioCollector {
                    onStreamFinished: slot.parseFrozen(text)
                }
                onExited: (code, status) => {
                    slot.sent = code === 0 ? wanted : "";
                    if (again) { again = false; slot.drive(); }
                }
            }
            // A screen that goes away takes its player with it.
            Component.onDestruction: {
                const name = (slot.modelData ? slot.modelData.name : "") || slot.boundScreen;
                if (name && LiveWallState.viaMpv && slot.sent !== "" && slot.sent !== "stop")
                    Quickshell.execDetached([Paths.bin + "/kuwai-livewall", "out-stop", name]);
            }

        LazyLoader {
            active: LiveWallState.ready && !LiveWallState.viaMpv && slot.hasVideo && !slot.slotObscured && !(slot.released && !slot.shouldPlay)

            PanelWindow {
                screen: slot.modelData
                anchors { top: true; bottom: true; left: true; right: true }
                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.layer: WlrLayer.Bottom
                // Outside kuwai-*: that rule blurs every kuwai-* surface, and a later
                // blur=false does not undo it. A full-screen video would pay
                // for a blur nobody can see. Same split as the screensaver.
                WlrLayershell.namespace: "kuwai.wallpaper-video"
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                mask: Region {}
                color: "transparent"

                Image {
                    anchors.fill: parent
                    visible: slot.frozenPath !== ""
                    source: slot.frozenPath !== "" ? "file://" + slot.frozenPath : ""
                    sourceSize: Qt.size(Math.round(width * Theme.pixelRatio(this)), Math.round(height * Theme.pixelRatio(this)))
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: false
                }
                Loader {
                    id: playerLoader
                    anchors.fill: parent
                    source: "VideoPlayback.qml"
                }
                Binding { target: playerLoader.item; property: "mediaPath"; value: slot.video; when: !!playerLoader.item }
                Binding { target: playerLoader.item; property: "playing"; value: slot.want === "play"; when: !!playerLoader.item }
                Binding { target: playerLoader.item; property: "fadeIn"; value: true; when: !!playerLoader.item }
            }
        }
        LazyLoader {
            id: stillLoader
            active: slot.showStill
            PanelWindow {
                screen: slot.modelData
                anchors { top: true; bottom: true; left: true; right: true }
                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.layer: WlrLayer.Bottom
                WlrLayershell.namespace: "kuwai.wallpaper"
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                mask: Region {}
                color: "transparent"
                Image {
                    anchors.fill: parent
                    source: slot.frozenPath !== "" ? "file://" + slot.frozenPath : ""
                    sourceSize: Qt.size(Math.round(width * Theme.pixelRatio(this)), Math.round(height * Theme.pixelRatio(this)))
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: false
                }
            }
        }
        LazyLoader {
            id: pondStillLoader
            active: slot.interactive && !slot.slotObscured && (!slot.wantInteractive || !slot.pondReady || slot.pondSleeping)
            onActiveChanged: if (!active) slot.pondStillReady = false
            PanelWindow {
                screen: slot.modelData
                anchors { top: true; bottom: true; left: true; right: true }
                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.layer: WlrLayer.Bottom
                WlrLayershell.namespace: "kuwai.wallpaper"
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                mask: Region {}
                color: "transparent"
                Image {
                    anchors.fill: parent
                    source: Qt.resolvedUrl("../../assets/screensaver/koipond.jpg")
                    sourceSize: Qt.size(Math.round(width * Theme.pixelRatio(this)), Math.round(height * Theme.pixelRatio(this)))
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: false
                    onStatusChanged: slot.pondStillReady = status === Image.Ready
                    Component.onCompleted: slot.pondStillReady = status === Image.Ready
                }
            }
        }
        LazyLoader {
            id: shaderLoader
            active: slot.shaderMode && !slot.slotObscured
            PanelWindow {
                id: shaderWin
                screen: slot.modelData
                anchors { top: true; bottom: true; left: true; right: true }
                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.layer: WlrLayer.Bottom
                WlrLayershell.namespace: "kuwai.wallpaper-shader"
                surfaceFormat { opaque: true }
                visible: hasStill
                property bool hasStill: false
                property int reloads: 0
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                mask: Region {}
                color: "transparent"
                readonly property size half: Qt.size(Math.max(1, Math.round(Theme.screenSize(slot.modelData, "width", 2) / 2)), Math.max(1, Math.round(Theme.screenSize(slot.modelData, "height", 2) / 2)))
                readonly property string wall: Hyde.wallpaperFor(slot.modelData ? slot.modelData.name : "")
                readonly property string wallUrl: wall !== "" ? "file://" + wall : ""
                property string drawn: ""
                function keepName() { if (slot.shaderName !== "") drawn = slot.shaderName; }
                Component.onCompleted: keepName()
                Connections { target: slot; function onShaderNameChanged() { shaderWin.keepName(); } }
                Connections { target: WallFx; function onPhaseChanged() { if (WallFx.phase === "") shaderWin.reloads++; } }
                Image {
                    id: shaderStill
                    visible: false
                    source: shaderWin.wallUrl === "" ? "" : shaderWin.wallUrl + "#" + shaderWin.reloads
                    retainWhileLoading: true
                    onStatusChanged: if (status === Image.Ready) shaderWin.hasStill = true
                    sourceSize: shaderWin.half
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: false
                }
                ShaderEffect {
                    id: shaderFx
                    anchors.fill: parent
                    visible: shaderWin.hasStill && shaderWin.drawn !== ""
                    property var wall: shaderStill
                    property vector2d size: Qt.vector2d(shaderWin.half.width, shaderWin.half.height)
                    property vector2d wallSize: Qt.vector2d(Math.max(1, shaderStill.implicitWidth), Math.max(1, shaderStill.implicitHeight))
                    property real time: 0
                    fragmentShader: shaderWin.drawn === "" ? "" : Qt.resolvedUrl("../../shaders/wall_" + shaderWin.drawn + ".frag.qsb")
                    Timer {
                        interval: Drawn.stepOf(shaderWin.drawn)
                        repeat: true
                        running: slot.shaderRunning && shaderFx.visible
                        onTriggered: shaderFx.time = (shaderFx.time + interval / 1000) % 3600
                    }
                }
            }
        }
        }
    }
}
