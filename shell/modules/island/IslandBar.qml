// The island bar (docs/ISLAND.md): kuwai's top bar as one island at the top
// centre of each monitor, a notch hanging from the top edge (or a floating
// pill: Settings.islandStyle). On with Settings.bar === "island" (`kuwai bar
// island`); otherwise it only appears to hold a panel, under Waybar.
//
//   rest     ◉  ● ▮ ● ●  23:29  ▂▄▆ ▭  0:07         (IslandRest: + live activities)
//   hover    app · window / clock · media or rings / workspaces · tray · battery   (IslandHover)
//   panel    calendar, power, launcher, settings, system, theme   (services/Island)
//
// Motion: width and height ride their own springs toward whatever is showing,
// so a change of mind mid-flight turns around without a seam. Growing uses a
// softer spring with a little give (Apple's island: response ≈ 0.42 s,
// damping ≈ 0.78); shrinking is firmer and a touch quicker. The old contents
// fade out early, the new ones fade in late and settle from 97 % scale, so
// the shape leads and the content follows.
//
// Mouse-only navigation: a panel opened from another one shows a back strip
// on top; a right click anywhere in a panel, or the mouse's back button, goes
// back (or closes the first panel). Keys: Esc. A click outside closes.
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/proximity.js" as Proximity
import "state.mjs" as IslandState
import "panelSwipe.mjs" as PanelSwipe
import "islandMorph.mjs" as Morph
import "islandGestures.mjs" as IslandGestures
import "wheelFlick.mjs" as Flick
import "../../services/dictationLive.mjs" as DL
import "../../services/recordSeat.mjs" as RecordSeat
import "../../services/stacking.mjs" as Stacking
import "../../services/keyProbe.mjs" as KeyProbe
import "../../services/fullscreenState.mjs" as FilmState

Scope {
    id: root

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property ShellScreen modelData
            screen: modelData

            readonly property var monitor: Hyprland.monitorFor(modelData)
            property var screenWs: monitor ? monitor.activeWorkspace : null
            // This screen, not the focused one: a film on the Acer must not
            // reserve a strip, and must not lift the laptop's notch.
            readonly property bool screenFullscreen: Island.filmWs(screenWs)
            readonly property string screenName: modelData ? modelData.name : screen ? screen.name : ""
            // The dynamic island floats below the edge (the reference); the
            // notch hangs from it (Settings → Bar & Island → Shape).
            readonly property var screenPrefs: Settings.islandFor(screenName)
            readonly property bool notch: screenPrefs.notch
            readonly property string restMode: screenPrefs.rest
            readonly property bool splitOn: screenPrefs.split
            readonly property bool activitiesShown: screenPrefs.activities === "all" || (screenPrefs.activities === "focused" && focusedHere)
            readonly property int restH: Math.max(34, Theme.sp(28))
            readonly property real restW: restRow.implicitWidth + 32
            readonly property int top: notch ? 0 : 6
            // The ears grow with the island (9 at rest → 14 open, on the
            // corners' own ramp), so a big panel flares out of the edge instead
            // of hanging from two small hooks. (Clove: shoulders 6 → open.)
            readonly property real ear: notch ? 9 + 5 * Math.max(0, Math.min(1, (frame.height - restH) / 24)) : 0

            readonly property bool showBar: Settings.bar === "island"
            // Tucked (Settings.islandTucked): no reserved strip; out only while
            // something is alive here or you're near it.
            readonly property bool tucked: showBar && screenPrefs.tucked
            readonly property bool outNow: !tucked || panelHere || notchMenuOpen || bannerHere || peekHere || deviceHere || grown || near || hovered
                                           || (Island.peek && Island.peekScreen === screenName) || (activitiesShown && restRow.activity !== "") || restRow.urgentActivity
                                           || Notifs.missedUrgent
            // Anything missed used to hold a hidden island out until you opened
            // the center: nearly every notification has an action, so Hidden
            // stopped hiding (Ctrl+Alt+W seemed not to work until a restart or a
            // visit to the list). It already showed as a toast or a moment; now
            // only an urgent one keeps the island out, and the dot waits there
            // for when you near it.
            readonly property bool panelHere: Island.panel !== "" && Island.screen === screenName
            property string shownPanel: ""
            property string fitPanel: ""
            function settleFit() { fitPanel = Morph.settledPanel(fitIn(panelScope.width, panelScope.height).shown, panelHere ? shownPanel : "", fitPanel); }
            property int panelSeq: 0
            property int glanceSeq: 0
            onShownPanelChanged: { panelSeq++; resetPanelDrag(); touchIdle(); fitPanel = ""; Qt.callLater(settleFit); }
            onGrownChanged: { glanceSeq++; if (!grown) { markExit(); resetGlanceWheel(); } }
            onHoverFullChanged: { glanceSeq++; if (!hoverFull) markExit(); resetGlanceWheel(); }
            onPanelHereChanged: {
                panelSeq++;
                resetPanelDrag();
                fitPanel = "";
                Qt.callLater(settleFit);
                // The calendar opened from a clock you clicked: that clock flies
                // up into it. Closing, it flies back to the island's clock on show.
                clockOpening = panelHere && Island.panel === "calendar" && !!clockStart && Date.now() - clockStartAt < 800;
                if (!panelHere) clockClosing = shownPanel === "calendar" && (hovered || restRow.clockShown);
                if (panelHere) {
                    glanceSeq++;
                    resetGlanceWheel();
                    const reused = shownPanel === Island.panel && !!panelLoader.item;
                    const known = reused ? null : knownPanelSize(Island.panel);
                    if (known) panelSize = known;
                    shownPanel = Island.panel;
                    panelLoader.focus = true;
                    if (reused && typeof panelLoader.item.reopened === "function") panelLoader.item.reopened();
                    grown = false;
                    pushed = false;
                    pull = 0;
                    armed = false;
                    armSeq++;
                    arm.seq = armSeq;
                    arm.restart();
                    win.touchIdle();
                } else {
                    markExit();
                    panelGhost.pending = "";
                    swapLater.stop();
                    surface.ghostOut.stop();
                    panelGhost.show = 0;
                    surface.panelIn.stop();
                    panelLoader.swapIn = 1;
                    win.holdNear();
                    armed = false;
                    armSeq++;
                    // Home to the notch; only Back to the island returns to the hover view.
                    const p = frameHover.point.position;
                    const landing = PanelSwipe.closeLanding({
                        backHome: Date.now() - backAt < 600,
                        hovered: hovered,
                        inHoverBox: frameHover.hovered && Math.abs(p.x - frame.width / 2) <= hoverSize.width / 2 && p.y <= hoverSize.height
                    });
                    backAt = 0;
                    grown = landing === "hover";
                    if (!grown && hovered) pushed = true;
                }
            }
            property real backAt: 0
            function backByPointer() {
                backAt = !Island.inner && Island.history.length === 1 && Island.history[0] === "island" ? Date.now() : 0;
                Island.back();
            }
            Connections {
                target: Island
                function onKeySeqChanged() { win.touchIdle(); }
                function onPanelChanged() {
                    if (!win.panelHere) return;
                    if (win.shownPanel !== "" && win.shownPanel !== Island.panel && pv.value > 0.9 && panelLoader.item && !Theme.reduceMotion && !win.keyed) {
                        panelGhost.width = panelLoader.width;
                        panelGhost.height = panelLoader.height;
                        panelGhost.y = panelScope.y + win.backH;
                        panelGhost.pending = Island.panel;
                        panelGhost.scheduleUpdate();
                        swapLater.restart();
                    } else {
                        panelGhost.pending = "";
                        swapLater.stop();
                        win.shownPanel = Island.panel;
                    }
                }
            }
            function swapNow() {
                if (!panelGhost.pending) return;
                panelGhost.pending = "";
                swapLater.stop();
                if (!win.panelHere) return;
                surface.ghostOut.stop();
                panelGhost.show = 1;
                surface.ghostOut.restart();
                win.shownPanel = Island.panel;
                if (win.fitIn(panelScope.width, panelScope.height).shown < 0.99) {
                    surface.panelIn.stop();
                    panelLoader.swapIn = 1;
                } else surface.panelIn.restart();
            }
            Timer {
                id: swapLater
                interval: 48
                onTriggered: win.swapNow()
            }
            // Another workspace: a panel left open would only be in the way (and its key would close it).
            Connections {
                target: win.monitor
                function onActiveWorkspaceChanged() {
                    if (win.panelHere) Island.close();
                    if (win.notchMenuOpen) Island.closeNotchMenu();
                }
            }
            // A panel left alone folds back by itself once the pointer has gone:
            // glance panels quickly, the ones you work in after a while.
            // Keyboard use counts as being there: a key any panel takes
            // (Island.noteKey), moving focus or typing starts the wait again,
            // and only ever restarts a wait already running (never past a hold
            // or the pointer). A field merely holding the focus doesn't: the
            // launcher focuses its search at once, and must still fold away.
            readonly property bool panelHolds: surface.bodyScrim.holds > 0 || (!!panelLoader.item && panelLoader.item.holdOpen === true)
            Timer {
                id: idle
                interval: ["calendar", "system", "power"].includes(win.shownPanel) && Island.via !== "key" ? 12000 : 30000
                running: win.panelHere && !win.hovered && !win.panelHolds
                onTriggered: if (win.panelHere && !win.hovered && !win.panelHolds) Island.close()
            }
            function touchIdle() { if (idle.running) idle.restart(); }
            Item {
                id: keyUse
                readonly property var item: Window.activeFocusItem
                onItemChanged: { win.touchIdle(); if (item && !item.visible) Qt.callLater(win.dropHiddenFocus); }
                Connections {
                    target: keyUse.item
                    ignoreUnknownSignals: true
                    function onTextChanged() { win.touchIdle(); }
                    function onCursorPositionChanged() { win.touchIdle(); }
                    function onVisibleChanged() { if (keyUse.item && !keyUse.item.visible) Qt.callLater(win.dropHiddenFocus); }
                }
            }
            function inPanel(it) {
                for (let p = it ? it.parent : null; p; p = p.parent) if (p === panelLoader) return true;
                return false;
            }
            function dropHiddenFocus() {
                for (let n = 0; n < 8; n++) {
                    const it = keyUse.item;
                    if (!win.panelHere || !panelScope.visible || !it || it.visible || !win.inPanel(it)) return;
                    const next = panelScope.keys.path.nearest(it);
                    if (next) { next.forceActiveFocus(Qt.TabFocusReason); return; }
                    it.focus = false;
                }
            }

            anchors.top: true
            // Wide enough for the widest panel (themes, 980) plus its shadow;
            // the mask keeps the empty sides click-through.
            // Never wider or taller than the screen itself (a small, portrait or
            // high-scale output); panels then fit inside it (panelSize).
            readonly property real maxWinW: Math.min(1120, Theme.screenSize(modelData, "width", 1120))
            readonly property real maxWinH: Math.min(640, Theme.screenSize(modelData, "height", 664) - 24)
            readonly property bool notchMenuOpen: Island.notchMenu && (Island.notchMenuScreen === "" || Island.notchMenuScreen === screenName) && !Saver.showing && !Saver.locked && !Saver.screensOff
            onNotchMenuOpenChanged: {
                resetMenuDrag();
                if (notchMenuOpen) {
                    intent.stop();
                    leave.stop();
                    glanceSeq++;
                    resetGlanceWheel();
                    grown = false;
                    pushed = false;
                    pull = 0;
                    menuArmed = false;
                    menuArmSeq++;
                    menuArm.seq = menuArmSeq;
                    menuArm.restart();
                    if (notchMenuLoader.item) notchMenuLoader.item.forceActiveFocus();
                } else {
                    markExit();
                    win.holdNear();
                    menuArmed = false;
                    menuArmSeq++;
                    if (hovered) pushed = true;
                }
            }
            readonly property real screenW: Theme.screenSize(modelData, "width", 1120)
            readonly property var voxStage: DL.stage({ phase: DictationLive.phase, here: voxHere, away: Saver.showing || Saver.locked || Saver.screensOff,
                panel: panelHere ? Island.panel : "", grown: grown, banner: bannerHere, peek: peekHere, device: deviceHere,
                activity: restRow.activity, bare: !showBar, auth: Island.authPending !== "",
                critical: (peekHere && !!Notifs.peek && Notifs.rank(Notifs.peek) === 0) || (bannerHere && !!Alerts.banner && Alerts.banner.level === "crit") })
            readonly property bool voxSplit: voxStage.mode === "split"
            readonly property real voxNeedW: 2 * (targetW / 2 + 14 + Theme.s2 + voxSat.naturalW + Theme.s4)
            readonly property string voxSeat: !showBar ? "alone" : voxNeedW <= screenW ? "beside" : "below"
            readonly property bool recHere: Clipboard.recordedOn.indexOf(screenName) >= 0
            readonly property var recSeatFacts: ({ here: recHere, anyFree: Clipboard.recAnyFree, follow: Clipboard.recMode === "follow",
                controls: Settings.recordControls, bare: !showBar, away: Saver.showing || Saver.locked || Saver.screensOff })
            readonly property string recShow: RecordSeat.recordShow(Object.assign({ recording: Clipboard.recSince > 0, reach: recReach }, recSeatFacts))
            readonly property bool recCanControl: !screenFullscreen && RecordSeat.recordShow(Object.assign({ recording: true, reach: true }, recSeatFacts)) === "satellite"
            onRecCanControlChanged: Clipboard.reportControls(screenName, recCanControl)
            QtObject {
                Component.onCompleted: Clipboard.reportControls(win.screenName, win.recCanControl)
                Component.onDestruction: Clipboard.reportControls(win.screenName, false)
            }
            readonly property bool recReaching: near || hovered || recSat.hovered
            property bool recReach: false
            onRecReachingChanged: { if (recReaching) { recReachOff.stop(); recReach = true; } else recReachOff.restart(); }
            Timer { id: recReachOff; interval: 450; onTriggered: if (!win.recReaching) win.recReach = false }
            readonly property bool recHold: recSat.out && recReach
            readonly property bool recOut: recShow === "satellite" && !screenFullscreen && !panelHere && !bannerHere && !peekHere && !deviceHere
            readonly property real recNeedW: 2 * (targetW / 2 + 14 + Theme.s2 + recSat.naturalW + Theme.s4)
            readonly property string recSeat: !showBar || !outNow ? "alone" : recNeedW <= screenW ? "beside" : "below"
            implicitWidth: Math.max(maxWinW, voxSplit || voxSat.out ? Math.min(screenW, voxNeedW) : 0, recOut || recSat.out ? Math.min(screenW, recNeedW) : 0)
            implicitHeight: maxWinH
            visible: !filmRest || filmFolding || voxSat.out || recSat.out
            exclusiveZone: showBar && !tucked && !screenFullscreen ? restH + top + (notch ? 2 : 6) : 0
            color: "transparent"
            WlrLayershell.namespace: "kuwai-islandbar"
            readonly property bool voxBelow: Stacking.drawnOn(Island.voxDrawn, screenName)
            WlrLayershell.layer: Stacking.islandLayer({ film: screenFullscreen, overFilm: overFilm, vox: voxBelow, shelf: Stacking.drawnOn(Island.shelves, screenName) }) === "overlay" ? WlrLayer.Overlay : WlrLayer.Top
            readonly property var filmHole: Stacking.filmHole(overFilm && voxBelow && frame.visible && frame.opacity > 0.01, screenW, frame.width, top + frame.height)
            onFilmHoleChanged: Island.setFilmHole(screenName, filmHole)
            Component.onDestruction: Island.setFilmHole(screenName, null)
            // The keyboard only for a panel you opened: a hover preview (the
            // music's art, the usage marks) took it exclusively, so just
            // resting the pointer on the notch stole typing from the window,
            // and a window that opened then (Satty) came up without focus.
            // (And for its card while you asked for it: Super+Ctrl+↵, Island.cardKeys.)
            WlrLayershell.keyboardFocus: !Island.authShowing && ((panelHere && !Island.keyless) || (Island.cardKeys && (peekHere || deviceHere || bannerHere)) || notchMenuOpen || split.pinnedHoverKind !== "")
                ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            mask: Region {
                item: frame.visible && frame.opacity > 0.01 ? frame : null
                // Minimal island: the strip along the top edge beside it counts too.
                Region { item: nearStrip.visible ? nearStrip : null }
                Region { item: frame.visible && win.hovered ? surface.slop : null }
                Region { item: split.hoverCardItem }
                Region { item: dropShelf.visible ? dropShelf : null }
                // The split island's pills (IslandSplit), while out.
                Region { item: split.pills.length > 0 && split.pills[0].visible && split.pills[0].enabled ? split.pills[0].inputTarget : null }
                Region { item: split.pills.length > 1 && split.pills[1].visible && split.pills[1].enabled ? split.pills[1].inputTarget : null }
                Region { item: split.pills.length > 2 && split.pills[2].visible && split.pills[2].enabled ? split.pills[2].inputTarget : null }
                Region { item: split.pills.length > 3 && split.pills[3].visible && split.pills[3].enabled ? split.pills[3].inputTarget : null }
                Region { item: split.pills.length > 4 && split.pills[4].visible && split.pills[4].enabled ? split.pills[4].inputTarget : null }
                Region { item: split.pills.length > 5 && split.pills[5].visible && split.pills[5].enabled ? split.pills[5].inputTarget : null }
                Region { item: split.pills.length > 6 && split.pills[6].visible && split.pills[6].enabled ? split.pills[6].inputTarget : null }
                Region { item: split.pills.length > 7 && split.pills[7].visible && split.pills[7].enabled ? split.pills[7].inputTarget : null }
                Region { item: split.pills.length > 8 && split.pills[8].visible && split.pills[8].enabled ? split.pills[8].inputTarget : null }
                Region { item: split.pills.length > 9 && split.pills[9].visible && split.pills[9].enabled ? split.pills[9].inputTarget : null }
                Region { item: split.leftBudTarget }
                Region { item: split.rightBudTarget }
                Region { item: voxSat.visible && voxSat.enabled ? voxSat.inputTarget : null }
                Region { item: recSat.visible ? recSat.inputTarget : null }
                Region { item: surface.notchBand.visible ? surface.notchBand : null }
                Region { item: surface.notchMenuBand.visible ? surface.notchMenuBand : null }
                Region { item: (win.panelHere && win.panelTracking) || (win.grown && win.glanceDragging) ? surface.panelWheelMask : null }
                Region { item: win.notchMenuOpen && win.menuTracking ? surface.menuWheelMask : null }
            }
            onRestWChanged: proximity.keepZone()
            property alias near: proximity.near
            function fold(ms) { return proximity.fold(ms); }
            readonly property alias proximityAvailable: proximity.proximityAvailable
            readonly property alias wantsProximity: proximity.wantsProximity
            readonly property alias zoneW: proximity.zoneW
            function inZone(slack) { return proximity.inZone(slack); }
            readonly property alias zoneHits: proximity.zoneHits
            function holdNear() { return proximity.holdNear(); }
            readonly property alias nearHover: proximity.nearHover
            readonly property alias nearOff: proximity.nearOff
            readonly property alias nearStrip: proximity.nearStrip
            IslandProximity { id: proximity; win: win }
            readonly property bool edgeOnly: (win.tucked || win.restMode === "minimal") && frameHover.hovered && frameHover.point.position.y < 6

            property bool armed: false
            property int armSeq: 0
            Timer { id: arm; property int seq: 0; interval: 160; onTriggered: if (win.panelHere && seq === win.armSeq) win.armed = true }
            HyprlandFocusGrab {
                windows: [win]
                active: win.panelHere && win.armed && !Island.keyless && !Island.authShowing
                onCleared: if (win.panelHere) Island.close()
            }
            property bool menuArmed: false
            property int menuArmSeq: 0
            Timer { id: menuArm; property int seq: 0; interval: 160; onTriggered: if (win.notchMenuOpen && seq === win.menuArmSeq) win.menuArmed = true }
            HyprlandFocusGrab {
                windows: [win]
                active: win.notchMenuOpen && win.menuArmed && !win.panelHere && !Island.authShowing
                onCleared: if (win.notchMenuOpen) Island.closeNotchMenu()
            }
            HyprlandFocusGrab {
                windows: [win]
                active: split.pinnedHoverKind !== "" && !win.panelHere && !win.notchMenuOpen && !Island.authShowing
                onCleared: split.closeHoverCard()
            }

            // ── Hover, with intent ───────────────────────────────────────
            property bool hovered: false
            property bool grown: false
            // Hover shows a glance (IslandGlance, one row); a click on it, or
            // Super+Alt+I, opens everything (IslandHover). "Everything" in
            // Settings skips the glance. Folding away starts over at the glance.
            property bool full: false
            // Why this screen's island is out (read-only):
            //   qs ipc -p ~/.local/share/kuwai/shell call islandbar-eDP-1 dump
            IpcHandler {
                enabled: win.screenName !== ""
                target: "islandbar-" + win.screenName
                // Grow as if hovered, for recordings and screenshots (no
                // pointer): glance | full | off.
                function hover(mode: string): void {
                    win.full = mode === "full";
                    win.grown = mode === "glance" || mode === "full";
                }
                function find(name: string): string {
                    const out = [];
                    const walk = it => {
                        if (!it || !it.visible) return;
                        if (it.objectName === name) out.push(win.boxOf(it));
                        for (const c of it.children) walk(c);
                    };
                    let root = win.contentItem;
                    while (root && root.parent) root = root.parent;
                    walk(root);
                    return JSON.stringify(out);
                }
                function dump(): string {
                    const ratio = Theme.pixelRatio(win.contentItem);
                    return JSON.stringify({ rendering: { windowScale: ratio, screenScale: win.screen.devicePixelRatio,
                        textMode: Settings.textByScreen[win.screen.name] || Settings.textRendering,
                        logical: [win.width, win.height], expectedPixels: [Math.round(win.width * ratio), Math.round(win.height * ratio)] },
                        tucked: win.tucked, outNow: win.outNow, near: win.near, hovered: win.hovered, grown: win.grown, full: win.full,
                        panelHere: win.panelHere, notchMenuOpen: win.notchMenuOpen, film: win.screenFullscreen, overFilm: win.overFilm, filmPeek: win.filmPeek, menuArmed: win.menuArmed, bannerHere: win.bannerHere, peekHere: win.peekHere, deviceHere: win.deviceHere,
                        peek: Island.peek && Island.peekScreen === win.screenName, activity: restRow.activity, missedUrgent: Notifs.missedUrgent,
                        wantsProximity: win.wantsProximity, nearHover: nearHover.hovered, frameHover: frameHover.hovered, slopHover: surface.slopHover.hovered,
                        overPills: win.overPills, compact: restRow.compact, menus: win.menus, nearOff: nearOff.running, zoneHits: win.zoneHits,
                        pointer: [Pointer.x, Pointer.y, Math.round(Pointer.speed), Pointer.wanted], inZone: win.inZone(20),
                        peekGeom: peekLoader.item ? peekLoader.item.geom() : null, frameH: frame.height, bodyH: surface.body.height,
                        springs: { m: m.value, fv: fv.value, pv: pv.value, mv: mv.value, sw: sw.value, sh: sh.value, need: win.needGlow }, reduceMotion: Theme.reduceMotion,
                        vox: { stage: win.voxStage, seat: win.voxSeat, out: voxSat.out, screen: DictationLive.screen, phase: DictationLive.phase } ,
                        rec: { show: win.recShow, here: win.recHere, reach: win.recReach, hover: recSat.hovered, seat: win.recSeat, out: recSat.out, box: recSat.out ? [Math.round(recSat.x), Math.round(recSat.y), Math.round(recSat.width), Math.round(recSat.height)] : null, on: Clipboard.recordedOn, paused: Clipboard.recPaused, clock: Clipboard.recClock(Clipboard.recElapsed) }, pills: split.pills.map(p => ({ name: p.name, out: p.out, reveal: p.reveal, layered: p.layered, box: p.out ? win.boxOf(p) : null })),
                        card: split.activeHoverKind, cardBox: win.boxOf(split.hoverCardItem), hidden: [split.hiddenLeft, split.hiddenRight],
                        buds: [win.boxOf(split.leftBudTarget), win.boxOf(split.rightBudTarget)], frameBox: win.boxOf(frame),
                        keys: KeyProbe.describe(keyUse.Window.active, keyUse.item, win.inPanel(keyUse.item)),
                        focus: KeyProbe.focusFacts(keyUse.item, keyUse.item ? keyUse.item.Accessible.name : "", !!keyUse.item && keyUse.item.Accessible.role === Accessible.List) });
                }
            }
            readonly property bool hoverFull: Settings.hoverView === "full" || full || peeked
            readonly property bool restIsGlance: (win.restMode === "minimal" || tucked) && Settings.hoverView === "glance" && proximityAvailable
            // Back to a glance next time, but only once the island has folded:
            // reset at once, the full view took the glance's size on its way
            // out and its sides squashed over the middle.
            Connections {
                target: m
                function onSettledChanged() { if (m.settled && !win.grown) win.full = false; }
            }
            // Over the workspace pills the island stays put: they're for clicking.
            readonly property bool overPills: restRow.pillsHovered || restRow.musicHovered || restRow.marksHovered || split.hovered
            // Minimal, reached on the island itself (not by the edge): the
            // compact row holds still under the pointer, so the art or a mark
            // you aimed at stays there; music opens Now Playing from it.
            property bool holdCompact: false
            function boxOf(item) {
                if (!item || !item.visible) return null;
                const at = item.mapToItem(null, 0, 0);
                return [Math.round(at.x), Math.round(at.y), Math.round(item.width), Math.round(item.height)];
            }
            // Reached by the island itself, kept by it and 8 px around (hit
            // slop): grazing its edge doesn't flicker it. A press there lets
            // go at once, so the next click reaches what's beneath.
            function syncHover() {
                const h = frameHover.hovered || surface.notchBandArea.containsMouse || surface.notchMenuBandArea.containsMouse || (hovered && surface.slopHover.hovered);
                if (h && !hovered) holdCompact = restRow.compact;
                if (!h) { holdCompact = false; pushed = false; }
                hovered = h;
                if (bannerHere || !h) Alerts.held = h && bannerHere;
                if (peekHere || !h) Notifs.peekHeld = h && peekHere;
                if (deviceHere || !h) Moments.cardHeld = h && deviceHere;
                if (agentMoment || !h) Moments.held = h && agentMoment;
            }
            // An agent's moment ("Claude · kuwai  Needs you") is something to act
            // on: under the pointer it holds (Moments.held) and the island doesn't
            // grow over it, or it vanished as you reached it (IslandRest acts on it).
            readonly property bool agentMoment: restRow.activity === "moment" && !!Moments.now && !!Moments.now.go
            onOverPillsChanged: { if (overPills) intent.stop(); else if (hovered && !grown && !notchMenuOpen) intent.restart(); }
            // A banner on show stays a banner under the pointer (so its button
            // can be clicked): hovering only grows the island when there's none.
            Timer {
                id: intent; interval: Settings.hoverDelay
                onTriggered: {
                    if (win.notchMenuOpen) return;
                    if (win.hovered && win.edgeOnly && !win.grown) { restart(); return; }
                    // Crossing it to the capsule on the other side: look again
                    // when the pointer has stopped or turned down onto it.
                    if (win.hovered && !win.grown && Proximity.crossing(surface.aim.vx() * 1000, surface.aim.vy() * 1000)) { restart(); return; }
                    // Now Playing only from the music's own parts (its art and
                    // waveform, MusicTap); resting on T3 or a dot in between
                    // opened the music too.
                    if (win.hovered && win.holdCompact && restRow.musicSides && restRow.musicHovered && !win.panelHere && !win.notchMenuOpen && !win.pushed) { Island.preview("media", win.screenName); return; }
                    const grow = IslandState.canGrow(
                        { hovered: win.hovered, panelHere: win.panelHere || win.notchMenuOpen, pushed: win.pushed },
                        { overPills: win.overPills, bannerHere: win.bannerHere, peekHere: win.peekHere, deviceHere: win.deviceHere, agentMoment: win.agentMoment }
                    );
                    if (grow && win.restIsGlance) { win.near = true; nearOff.stop(); return; }
                    win.grown = grow;
                }
            }
            // Open tray menus (TrayRow): the pointer is on the menu, not the
            // island, but the island must stay grown or the menu loses its anchor.
            property int menus: 0
            onMenusChanged: if (menus === 0 && !hovered) leave.restart()
            Timer { id: leave; interval: Theme.hoverLeaveMs; onTriggered: if (win.glanceDragging) restart(); else if (!win.hovered && win.menus === 0 && !win.notchMenuOpen) win.grown = false }
            onHoveredChanged: {
                if (notchMenuOpen) { intent.stop(); leave.stop(); }
                else hovered ? intent.restart() : leave.restart();
                if (hovered) previewOut.stop(); else if (panelHere && Island.previewing) previewOut.restart();
                if (!hovered && near) fold(450);
            }
            // A previewed panel folds when you leave, after a grace, never mid-growth.
            Timer {
                id: previewOut
                interval: Theme.hoverLeaveMs + Theme.durBase
                onTriggered: {
                    if (!(Island.previewing && win.panelHere && !win.hovered && win.menus === 0)) return;
                    if (!sh.settled || !sw.settled) { restart(); return; }
                    Island.close();
                }
            }
            // Super+Alt+I (Island.peek): grow here as if hovered, for a moment.
            readonly property bool peeked: Island.peek && Island.peekScreen === screenName
            onPeekedChanged: {
                if (peeked && !panelHere && !notchMenuOpen) { if (bannerHere) Alerts.dismiss(); pushed = false; grown = true; }
                else if (!peeked && !hovered && menus === 0) grown = false;
            }

            // Critically damped both ways (ratio 1.0): the shape lands without
            // overshoot, so quick back-to-back changes (a flick through the
            // switcher, a HUD pulse) never jiggle. Growing ~0.33 s, shrinking a
            // touch firmer and quicker.
            // From a key the same morph runs, just quicker (~0.15 s): it is the
            // same object whether you click or press Super+A, so it moves the
            // same way; it only must not make a keypress wait.
            readonly property bool keyed: Island.via === "key"
            readonly property var grow: keyed ? Theme.surfaceKeyIn : Theme.surfaceIn
            readonly property var shrink: keyed ? Theme.surfaceKeyOut : Theme.surfaceOut
            Spring { id: m; tier: win.grown ? win.grow : win.shrink; epsilon: 0.001; target: win.grown && !win.panelHere && !win.notchMenuOpen ? 1 : 0 }
            // Glance → everything: the content crossfades as the shape grows.
            Spring { id: fv; tier: win.hoverFull ? win.grow : win.shrink; epsilon: 0.001; target: win.grown && win.hoverFull && !win.notchMenuOpen ? 1 : 0 }
            Spring { id: pv; tier: win.panelHere ? win.grow : win.shrink; epsilon: 0.001; target: win.panelHere ? 1 : 0 }
            Spring { id: mv; tier: win.notchMenuOpen ? win.grow : win.shrink; epsilon: 0.001; target: win.notchMenuOpen ? 1 : 0 }

            // ── One clock, two places ────────────────────────────────────
            // Clicking the time (at rest or in the hover view) opens the
            // calendar, and the clock you clicked travels into the calendar's
            // header instead of fading: one object, two places (the Dynamite
            // video's best idea). Its travel is the panel's own spring (pv), so
            // the clock and the shape can't drift apart, and catching it
            // mid-way works. The targets move while the shape springs, so it
            // follows them every frame, only while it flies.
            property Item clockStart: null
            property real clockStartAt: 0
            function clockFrom(item) { clockStart = item; clockStartAt = Date.now(); }
            property bool clockOpening: false
            property bool clockClosing: false
            readonly property Item calClock: shownPanel === "calendar" && panelLoader.item ? (panelLoader.item.clockItem || null) : null
            readonly property bool clockFlying: !!calClock && !Theme.reduceMotion && pv.value > 0.002 && pv.value < 0.995
                && (panelHere ? clockOpening : clockClosing)
            // Where the island's clock is now: the glance's, the hover view's,
            // or the one at rest (whichever shows).
            function islandClock() {
                if (grown) { const L = hoverFull ? hoverLoader : glanceLoader; return L.item ? L.item.clockItem : null; }
                return restRow.clockShown ? restRow.clockItem : null;
            }
            property point flyFrom: Qt.point(0, 0)
            property real flySize: 15
            function placeFlyer() {
                if (!calClock) return;
                const isl = panelHere ? clockStart : islandClock();
                if (isl && isl.width > 0) { flyFrom = isl.mapToItem(surface.body, 0, 0); flySize = isl.size || 15; }
                const a = calClock.mapToItem(surface.body, 0, 0);
                const k = Math.max(0, Math.min(1, pv.value));
                surface.flyer.x = flyFrom.x + (a.x - flyFrom.x) * k;
                surface.flyer.y = flyFrom.y + (a.y - flyFrom.y) * k;
                const s0 = flySize / surface.flyer.size;
                surface.flyer.scale = s0 + (1 - s0) * k;
            }
            onClockFlyingChanged: if (clockFlying) placeFlyer(); else if (pv.value >= 0.995 || pv.value <= 0.002) { clockOpening = false; clockClosing = false; }
            FrameAnimation { running: win.clockFlying; onTriggered: win.placeFlyer() }
            Binding { target: win.calClock ? panelLoader.item : null; property: "clockHidden"; value: win.clockFlying; when: !!win.calClock }
            Binding { target: panelLoader.item; property: "now"; value: win.now; when: win.shownPanel === "calendar" && !!panelLoader.item }
            Binding { target: glanceLoader.item; property: "clockHidden"; value: win.clockFlying; when: !!glanceLoader.item }
            Binding { target: hoverLoader.item; property: "clockHidden"; value: win.clockFlying; when: !!hoverLoader.item }

            readonly property bool sectioned: Island.isSection(shownPanel)
            readonly property real liveBackH: Island.canBack || sectioned ? Theme.sp(34) : 0
            property real backH: 0
            property bool shownCanBack: false
            property string shownBackLabel: "Back"
            Binding on backH { value: win.liveBackH; when: win.panelHere; restoreMode: Binding.RestoreNone }
            Binding on shownCanBack { value: Island.canBack; when: win.panelHere; restoreMode: Binding.RestoreNone }
            Binding on shownBackLabel { value: Island.backLabel || Island.titleOf(Island.history[Island.history.length - 1]) || "Back"; when: win.panelHere; restoreMode: Binding.RestoreNone }
            // A panel's own size, but never past the window (room for the shadow):
            // on a normal screen nothing changes, on a small one it fits.
            readonly property size livePanelSize: panelLoader.item
                ? Qt.size(Math.min(panelLoader.item.implicitWidth, maxWinW - 40), Math.min(panelLoader.item.implicitHeight + backH, maxWinH - 40))
                : Qt.size(Theme.panelS, 300)
            property size panelSize: Qt.size(Theme.panelS, 300)
            Binding on panelSize { value: win.livePanelSize; when: win.panelHere && !!panelLoader.item && panelLoader.item.implicitHeight > 0 && panelLoader.item.implicitWidth > 0; restoreMode: Binding.RestoreNone }
            property var panelSizes: ({})
            onPanelSizeChanged: if (panelHere && shownPanel === Island.panel && !!panelLoader.item && panelLoader.item.implicitHeight > 0 && panelLoader.item.implicitWidth > 0) panelSizes[shownPanel] = Qt.size(panelSize.width, panelSize.height)
            function knownPanelSize(name) {
                if (panelSizes[name]) return panelSizes[name];
                if (name === "launcher") return Qt.size(Math.min(Theme.panelM, maxWinW - 40), Math.min(64 + Math.max(3, Math.floor(350 / Theme.sp(50))) * Theme.sp(50) + Theme.sp(52), maxWinH - 40));
                return null;
            }
            readonly property size liveMenuSize: notchMenuLoader.item
                ? Qt.size(Math.min(notchMenuLoader.item.implicitWidth, maxWinW - 40), Math.min(notchMenuLoader.item.implicitHeight, maxWinH - 40))
                : Qt.size(Theme.sp(272), Theme.sp(380))
            property size menuSize: Qt.size(Theme.sp(272), Theme.sp(380))
            Binding on menuSize { value: win.liveMenuSize; when: win.notchMenuOpen && !!notchMenuLoader.item && notchMenuLoader.item.implicitHeight > 0 && notchMenuLoader.item.implicitWidth > 0; restoreMode: Binding.RestoreNone }
            // Expanded, recent background work from the assistant gets a row at the bottom.
            // Its width is IslandHover's own (wider with many agent accounts,
            // so the rings clear both sides); 720 until it's loaded.
            readonly property size hoverSize: !hoverFull
                ? Qt.size(glanceLoader.item ? Math.min(glanceLoader.item.implicitWidth, maxWinW - 40) : 460, glanceLoader.item ? glanceLoader.item.implicitHeight : 52)
                : Qt.size(hoverLoader.item ? Math.min(hoverLoader.item.implicitWidth, maxWinW - 40) : 720,
                          hoverLoader.item ? hoverLoader.item.implicitHeight : 148 + (OllamaService.recentWork.length || OllamaService.bgWorking ? 38 : 0))
            // A warning grows the island too (below panels and hover in priority).
            readonly property bool bannerHere: Alerts.banner !== null && Notifs.fullscreenLevelOk(Alerts.banner.level, screenFullscreen) && screenName === (Screens.present(Alerts.bannerOn) ? Alerts.bannerOn : Screens.focusedName) && !panelHere && !notchMenuOpen && !grown
            Spring { id: bv; tier: win.bannerHere ? win.grow : win.shrink; epsilon: 0.001; target: win.bannerHere ? 1 : 0 }
            // A notification that matters peeks the same way (below a warning).
            readonly property bool peekHere: Notifs.peek !== null && !Notifs.peek.discard && !Notifs.peekWaits && Notifs.fullscreenRankOk(Notifs.peek, screenFullscreen) && screenName === (Screens.present(Notifs.peekOn) ? Notifs.peekOn : Screens.focusedName) && !panelHere && !notchMenuOpen && !grown && !bannerHere
            Spring { id: nv; tier: win.peekHere ? win.grow : win.shrink; epsilon: 0.001; target: win.peekHere ? 1 : 0 }
            // A device connecting or going (Moments.card), below both.
            readonly property bool deviceHere: Moments.card !== null && Notifs.fullscreenCardOk(Moments.card, screenFullscreen) && screenName === (Screens.present(Moments.cardOn) ? Moments.cardOn : Screens.focusedName) && !panelHere && !notchMenuOpen && !grown && !bannerHere && !peekHere
            Spring { id: dv; tier: win.deviceHere ? win.grow : win.shrink; epsilon: 0.001; target: win.deviceHere ? 1 : 0 }

            // ── Pushing a card back ──────────────────────────────────────
            // A banner, notification or device card isn't something to sit
            // through: drag it up (it follows, rubber-banded, and goes on
            // release past 18 px or a flick), scroll on it, or right-click.
            // The island then stays at rest until the pointer leaves.
            readonly property bool cardHere: bannerHere || peekHere || deviceHere
            readonly property bool askingMoment: agentMoment && !!Moments.now && (!!Moments.now.sticky || !!Moments.now.asks) && Notifs.fullscreenLevelOk(Moments.now.sticky ? "crit" : "warn", screenFullscreen)
            readonly property string voxScreen: DictationLive.screen === "" ? "" : (Screens.present(DictationLive.screen) ? DictationLive.screen : Screens.focusedName)
            readonly property bool voxHere: DictationLive.inIsland && (voxScreen === "" || voxScreen === screenName)
            readonly property bool voxWords: voxHere && DictationLive.wordsHere(screenName) && restRow.activity === "vox" && !panelHere && !notchMenuOpen && !grown && !cardHere
            Spring { id: wv; tier: win.voxWords ? win.grow : win.shrink; epsilon: 0.001; target: win.voxWords ? 1 : 0 }
            readonly property real voxWordsH: voxWords && surface.voxWordsLoader.item ? surface.voxWordsLoader.item.implicitHeight : 0
            property bool filmPeek: false
            readonly property bool filmWants: panelHere || notchMenuOpen || grown || cardHere || askingMoment || voxHere || peeked || filmPeek || dropShelf.open
            readonly property bool filmFolding: sh.value > 1 || pv.value > 0.01 || mv.value > 0.01 || m.value > 0.01 || nv.value > 0.01 || bv.value > 0.01 || dv.value > 0.01 || wv.value > 0.01
            readonly property bool overFilm: FilmState.overFilm({ fullscreen: screenFullscreen, wants: filmWants, folding: filmFolding })
            IslandFilmEdge { win: win }
            property var foldTail: null
            function foldedByWheel() {
                foldTail = Flick.folded(Date.now(), 1);
                foldTailEnd.restart();
            }
            Timer { id: foldTailEnd; interval: Flick.TAIL_GAP_MS; onTriggered: win.foldTail = null }
            property real pull: 0
            property bool committing: false
            property bool pushed: false
            Behavior on pull { enabled: !win.menuTracking && !surface.pushDrag.active && !win.committing && !win.glanceDragging && !win.panelTracking && !surface.cardWheelLet.running; NumberAnimation { duration: Theme.settleMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            function rubber(d, dim) { return pullGesture.rubber(d, dim); }
            function pushBack(v) { return pullGesture.pushBack(v); }
            property alias panelTracking: pullGesture.panelTracking
            function panelPull(up) { return pullGesture.panelPull(up); }
            function panelLet(vy) { return pullGesture.panelLet(vy); }
            function resetPanelDrag() { return pullGesture.resetPanelDrag(); }
            readonly property alias menuTracking: pullGesture.menuTracking
            function menuPull(up) { return pullGesture.menuPull(up); }
            function menuLet(vy) { return pullGesture.menuLet(vy); }
            function resetMenuDrag() { return pullGesture.resetMenuDrag(); }
            property alias glanceDragging: pullGesture.glanceDragging
            function glancePull(dy) { return pullGesture.glancePull(dy); }
            function glanceRelease(dy, v) { return pullGesture.glanceRelease(dy, v); }
            function resetGlanceWheel() { return pullGesture.resetGlanceWheel(); }
            function glanceWheel(up) { return pullGesture.glanceWheel(up); }
            IslandPull { id: pullGesture; win: win }
            // The assistant working with its panel closed (or just finished): the edge light below.
            readonly property bool assistHere: (OllamaService.bgWorking || !!OllamaService.bgDone)
                && !panelHere && !notchMenuOpen && !grown && !bannerHere && !peekHere && !deviceHere
            // The notch's corners round out as it grows: 14 at rest, 30 from
            // ~24 px taller. (They switched at the first pixel of growth, so
            // the corners jumped as a hover began.)
            readonly property real shapeRadius: 14 + 16 * Math.max(0, Math.min(1, (frame.height - restH) / 24))
            // ── Something waits on you ───────────────────────────────────
            // An agent asking (permission, a question): Claude, Codex, agy,
            // Cursor in kitty (kittymux), a T3 thread, the assistant's own
            // approval. The notch's rim is lit for as long as it waits (a
            // still light, so no frames; it blooms once as it starts and again
            // when one more joins). The glance says who, and takes you there.
            readonly property var waitingAgents: Agents.stack("needs")
            readonly property int waitingCount: Agents.needN + (OllamaService.pendingRequest ? 1 : 0)
            readonly property string waitingWho: {
                if (waitingCount > 1) return waitingCount + " need you";
                const a = waitingAgents[0];
                if (a) return Kittymux.agentLabel(a.agent) + " needs you";
                if (Agents.next && Agents.next.rank === 0) return Kittymux.agentLabel(Agents.next.agent) + " needs you";
                return OllamaService.pendingRequest ? "Assistant asks" : "";
            }
            function goWaiting() {
                if (Agents.go(Agents.next)) return;
                if (OllamaService.pendingRequest) OllamaService.openSession(OllamaService.draftSessionId);
            }
            // Lit at rest, glancing and in the hover view; a panel over it says enough.
            // What's out in a capsule (IslandSplit) lights its capsule instead.
            readonly property int waitingHere: waitingCount - (split.agentsHold ? Agents.needN : 0)
            readonly property real needTarget: waitingHere > 0 && !panelHere && !notchMenuOpen ? 1 : 0
            property real needGlow: 0
            property int lastWaiting: 0
            onNeedTargetChanged: needIn.go(needTarget > 0 && needGlow < 0.05)
            onWaitingCountChanged: {
                if (waitingCount > lastWaiting && needTarget > 0) needIn.go(true);
                lastWaiting = waitingCount;
            }
            // Arriving: a flare, then it settles to a steady light (one bloom,
            // not a pulse that runs as long as it waits). Going: a fade.
            SequentialAnimation {
                id: needIn
                function go(bloom) {
                    stop();
                    const lit = win.needTarget > 0;
                    needFlare.to = lit && bloom && !Theme.reduceMotion ? 1.7 : win.needGlow;
                    needFlare.duration = needFlare.to === win.needGlow ? 0 : Theme.pulseMs;
                    needSettle.to = win.needTarget;
                    needSettle.duration = !lit ? Theme.exitMs * 2 : Theme.reduceMotion ? Theme.microMs : Theme.breatheMs * 2;
                    start();
                }
                NumberAnimation { id: needFlare; target: win; property: "needGlow"; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                NumberAnimation { id: needSettle; target: win; property: "needGlow"; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
            }
            // Expanded with a whole message (a mail, a comment): room to read it.
            readonly property real peekH: Notifs.peekExpanded ? (peekLoader.item ? Math.min(peekLoader.item.wantH, maxWinH - 40) : 172) : Theme.sp(76) + (peekLoader.item ? peekLoader.item.restGrow : 0)
            readonly property real bannerH: bannerHere && surface.alertLoader.item ? surface.alertLoader.item.implicitHeight : 72
            readonly property real targetW: panelHere ? panelSize.width : notchMenuOpen ? menuSize.width : grown ? hoverSize.width : bannerHere ? Theme.cardW : peekHere ? Theme.cardW : deviceHere ? surface.deviceLoader.cardW : voxWords ? Math.max(restRow.implicitWidth + 32, Theme.cardW) : restRow.implicitWidth + 32
            readonly property bool filmRest: screenFullscreen && !filmWants
            readonly property real cardH: surface.deviceLoader.item ? Math.min(maxWinH - 40, Math.max(84, surface.deviceLoader.item.implicitHeight)) : 84
            readonly property real targetH: panelHere ? panelSize.height : notchMenuOpen ? menuSize.height : grown ? hoverSize.height : bannerHere ? bannerH : peekHere ? peekH : deviceHere ? cardH : filmRest ? 0 : restH + voxWordsH
            // Published so surfaces that grow out of the island (the HUD, the
            // clipboard) start from the shape actually on screen: rest, banner,
            // hover or panel. Changes with the state, not per frame.
            onTargetWChanged: Island.setRestWidth(screenName, targetW)
            Component.onCompleted: { Island.setRestWidth(screenName, targetW); Island.setReach(screenName, reach); needGlow = needTarget; lastWaiting = waitingCount; }
            readonly property real reach: (showBar ? outNow : panelHere || grown || bannerHere || peekHere || deviceHere) ? Math.round(top + targetH) : 0
            onReachChanged: Island.setReach(screenName, reach)
            readonly property var restShape: [restW, restH, top, notch]
            onRestShapeChanged: Island.setRestShape(screenName, restW, restH, top, notch)
            // Drawn at an even whole width, so it grows a pixel each side at
            // once: centred with a rounded x but a fractional width, the left
            // edge stepped while the right glided, and centred content
            // re-rounded against both — the island shimmied ±1 px as it grew.
            function reveal(v, arriving) { return Morph.reveal(v, arriving); }
            function fitIn(cw, ch) { return Morph.fitIn(shapeW, frame.height, cw, ch); }
            property real exitW: 0
            property real exitH: 0
            function markExit() { exitW = shapeW; exitH = frame.height; }
            function exitScale(cw, ch) { return Morph.exitScale(shapeW, frame.height, Math.min(cw, exitW), Math.min(ch, exitH)); }
            onBannerHereChanged: if (!bannerHere) markExit()
            onPeekHereChanged: if (!peekHere) markExit()
            onDeviceHereChanged: if (!deviceHere) markExit()
            readonly property real shapeW: 2 * Math.round(Math.max(0, sw.value) / 2)
            Spring { id: sw; tier: win.targetW >= sw.value ? win.grow : win.shrink; epsilon: 0.3; target: win.targetW; Component.onCompleted: settle() }
            Spring { id: sh; tier: win.targetH >= sh.value ? win.grow : win.shrink; epsilon: 0.3; target: win.targetH; Component.onCompleted: settle() }

            readonly property alias activeWs: workspaces.activeWs
            readonly property alias special: workspaces.special
            readonly property alias mine: workspaces.mine
            readonly property alias focusedHere: workspaces.focusedHere
            readonly property alias screenWin: workspaces.screenWin
            readonly property alias wsList: workspaces.wsList
            readonly property alias others: workspaces.others
            IslandWorkspaces { id: workspaces; win: win }
            // One player for every part (services/Media: it stays the one you
            // used until another starts playing; pausing no longer swaps it).
            readonly property var player: Media.active
            property bool mediaDetached: false
            readonly property bool mediaAside: IslandGestures.mediaAside({ split: splitOn, detached: mediaDetached, focused: focusedHere })
            readonly property bool canAttachMedia: IslandGestures.canAttachMedia({ split: splitOn, detached: mediaDetached, focused: focusedHere })
            function detachMedia() { if (splitOn) mediaDetached = true; }
            function attachMedia() {
                if (!canAttachMedia) return false;
                mediaDetached = false;
                return true;
            }
            readonly property bool mediaOnStage: restRow.activity === "media"
            Timer {
                id: mediaFold
                interval: IslandGestures.MEDIA_FOLD_MS
                running: IslandGestures.mediaFolds({ split: win.splitOn, focused: win.focusedHere, onStage: win.mediaOnStage,
                    hovered: win.hovered, panel: win.panelHere, grown: win.grown })
                onTriggered: win.detachMedia()
            }
            onPlayerChanged: if (!player) mediaDetached = false
            onMediaDetachedChanged: if (mediaDetached) split.musicHiddenKey = ""
            onSplitOnChanged: if (!splitOn) win.mediaDetached = false
            readonly property bool splitHasHidden: split.hasHidden
            readonly property int splitHiddenCount: Math.max(split.hiddenCount, Island.rehearseHiddenMarks.length)
            readonly property bool askCarousel: split.askCarousel
            readonly property bool usageCarousel: split.usageCarousel
            function restoreSplit() { return split.restoreHidden(); }
            function restoreSplitSide(side) { return split.restoreSide(side); }
            function sideSwipe(rawX, vx) {
                const act = IslandGestures.notchSwipeOutcome({
                    axis: "x",
                    rawX: rawX,
                    vx: vx,
                    hasHidden: splitHasHidden,
                    hiddenLeft: split.hiddenLeft,
                    hiddenRight: split.hiddenRight,
                    askCarousel: askCarousel,
                    usageCarousel: usageCarousel,
                    mediaOnStage: mediaOnStage,
                    mediaDetached: mediaDetached,
                    canAttach: !!canAttachMedia,
                    splitOn: splitOn,
                    swipeThreshold: Theme.swipeThreshold,
                    swipeFlick: Theme.swipeFlick
                });
                if (act === "restoreLeft") return restoreSplitSide(-1);
                if (act === "restoreRight") return restoreSplitSide(1);
                if (act === "restoreHidden") return restoreSplit();
                if (act === "nextAsk") return stepAsk(1);
                if (act === "prevAsk") return stepAsk(-1);
                if (act === "nextUsage") return stepLimit(1);
                if (act === "prevUsage") return stepLimit(-1);
                if (act === "detachMedia") return detachMedia();
                if (act === "attachMedia") return attachMedia();
                return false;
            }
            Connections {
                target: Island
                function onUnhideRequested() { win.restoreSplit(); }
                function onRestoreOneRequested(key) { split.restoreOne(key); }
            }
            function stepAsk(delta) { return split.stepAsk(delta); }
            function stepLimit(delta) { return split.stepLimit(delta); }
            function toggleNotchMenu() { Island.toggleNotchMenu(win.screenName); }
            readonly property bool showMedia: Settings.hoverMedia && player !== null
            property date now: new Date()
            // Once a minute, on the minute (the clock shows hours:minutes);
            // every second only when it shows seconds.
            Timer {
                id: clockTick
                running: !Saver.showing && !Saver.locked && !Saver.screensOff; repeat: true; triggeredOnStart: true
                function next() { return Settings.showSeconds ? 1000 - (Date.now() % 1000) + 5 : 60000 - (Date.now() % 60000) + 20; }
                interval: 1000
                onTriggered: { win.now = new Date(); interval = next(); }
            }
            Connections {
                target: Settings
                function onShowSecondsChanged() { if (clockTick.running) clockTick.restart(); }
            }

            readonly property alias restRow: surface.restRow
            readonly property alias panelLoader: surface.panelLoader
            readonly property alias frame: surface.frame
            readonly property alias split: surface.split
            readonly property alias recSat: surface.recSat
            readonly property alias panelGhost: surface.panelGhost
            readonly property alias notchMenuLoader: surface.notchMenuLoader
            readonly property alias glanceLoader: surface.glanceLoader
            readonly property alias hoverLoader: surface.hoverLoader
            readonly property alias panelScope: surface.panelScope
            readonly property alias frameHover: surface.frameHover
            readonly property alias peekLoader: surface.peekLoader
            readonly property alias voxSat: surface.voxSat
            readonly property alias bv: bv
            readonly property alias dropShelf: dropShelf
            readonly property alias dv: dv
            readonly property alias foldTailEnd: foldTailEnd
            readonly property alias fv: fv
            readonly property alias m: m
            readonly property alias mv: mv
            readonly property alias nv: nv
            readonly property alias pv: pv
            readonly property alias sh: sh
            readonly property alias wv: wv
            property Item panelKeys: Item {
                Keys.onEscapePressed: { Island.noteKey(); Island.back(); }
                Keys.onPressed: event => {
                    Island.noteKey();
                    if (panelScope.keys.handle(event, panelScope.Window.window)) { event.accepted = true; return; }
                    // ⌥1–4: the sections (keys the panel didn't take bubble here).
                    if (win.sectioned && (event.modifiers & Qt.AltModifier) && event.key >= Qt.Key_1 && event.key <= Qt.Key_4) {
                        const s = Island.sections[event.key - Qt.Key_1];
                        if (s) { Island.via = "key"; Island.switchTo(s.id); event.accepted = true; return; }
                    }
                    if (win.sectioned && (event.modifiers & Qt.AltModifier) && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) {
                        const ids = Island.sections.map(x => x.id), at = ids.indexOf(win.shownPanel);
                        Island.via = "key";
                        Island.switchTo(ids[(at + (event.key === Qt.Key_Left ? ids.length - 1 : 1)) % ids.length]);
                        event.accepted = true;
                        return;
                    }
                    event.accepted = false;
                }
            }
            property Item backKeys: Item { Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { Island.noteKey(); Island.back(); e.accepted = true; } } }
            IslandSurface {
                id: surface
                anchors.fill: parent
                win: win
            }
            DropShelf {
                id: dropShelf
                screenName: win.screenName
                x: Math.round(Math.max(Theme.s2, Math.min(win.width - width - Theme.s2, frame.x + frame.width / 2 - width / 2)))
                y: Math.round(frame.y + frame.height + Theme.s2)
            }
        }
    }
}
