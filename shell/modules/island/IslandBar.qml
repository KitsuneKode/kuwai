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
            readonly property bool screenFullscreen: !!screenWs && screenWs.hasFullscreen
            readonly property string screenName: modelData ? modelData.name : screen ? screen.name : (Quickshell.screens[0] ? Quickshell.screens[0].name : "")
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
                    ghostOut.stop();
                    panelGhost.show = 0;
                    panelIn.stop();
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
                ghostOut.stop();
                panelGhost.show = 1;
                ghostOut.restart();
                win.shownPanel = Island.panel;
                if (win.fitIn(panelScope.width, panelScope.height).shown < 0.99) {
                    panelIn.stop();
                    panelLoader.swapIn = 1;
                } else panelIn.restart();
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
            readonly property bool panelHolds: bodyScrim.holds > 0 || (!!panelLoader.item && panelLoader.item.holdOpen === true)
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
            exclusiveZone: showBar && !tucked && !screenFullscreen ? restH + top + (notch ? 2 : 6) : 0
            color: "transparent"
            WlrLayershell.namespace: "kuwai-islandbar"
            // The resting notch stays under a fullscreen window. A peek, a
            // warning or a moment lifts this window for that card only.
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
                Region { item: frame.visible && win.hovered ? slop : null }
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
                Region { item: notchBand.visible ? notchBand : null }
                Region { item: notchMenuBand.visible ? notchMenuBand : null }
                Region { item: (win.panelHere && win.panelTracking) || (win.grown && win.glanceDragging) ? panelWheelMask : null }
                Region { item: win.notchMenuOpen && win.menuTracking ? menuWheelMask : null }
            }
            // Nearing the island: the pointer resting on the top edge over it
            // (its resting width and 80 px either side, not the grown one, so
            // passing along the edge to a tab doesn't catch it) shows the
            // minimal island's details, or the tucked island itself. A brief
            // rest (90 ms) tells reaching it from passing by. It folds away
            // 450 ms after the pointer has left both the edge and the island.
            property bool near: false
            Item {
                id: nearStrip
                visible: win.proximityAvailable && (win.restMode === "minimal" || win.tucked)
                width: Math.max(win.zoneW + 160, 360); height: 4
                x: Math.round((win.width - width) / 2); y: 0
                HoverHandler { id: nearHover; enabled: nearStrip.visible; onHoveredChanged: { win.dwellRetries = 0; if (hovered) { nearOff.stop(); nearDwell.restart(); } else { nearDwell.stop(); if (win.near) win.fold(450); } } }
            }
            property int dwellRetries: 0
            Timer {
                id: nearDwell
                interval: 90
                onTriggered: {
                    if (!nearHover.hovered || !win.proximityAvailable) { win.dwellRetries = 0; return; }
                    if (Proximity.edgeSettled(Pointer, Date.now())) { win.near = true; win.dwellRetries = 0; return; }
                    win.dwellRetries++;
                    if (win.dwellRetries < IslandState.MAX_DWELL_RETRIES) restart();
                }
            }
            Timer { id: nearOff; interval: 450; onTriggered: if (!win.hovered && !nearHover.hovered && !win.inZone(20) && !win.onCapsule) win.near = false }
            // A fast exit folds it almost at once; a drift away gets the grace.
            function fold(ms) { nearOff.interval = ms; nearOff.restart(); }
            // Nearing from below or the sides too, 30–60 px out (services/
            // Pointer asks Hyprland where the pointer is; no input region, so
            // the windows under this zone keep every click). The zone: 56 px
            // either side of the resting island, 48 px below it. Not a false
            // positive: two samples in a row inside it (≈160 ms), each one
            // reaching (resting, or heading up at it) rather than passing by
            // (services/proximity.js). Out: 20 px of slack, then the fold
            // (150 ms when leaving fast, 450 ms drifting away).
            readonly property bool proximityAvailable: showBar && !screenFullscreen && !Saver.showing && !Saver.locked && !Saver.screensOff
            readonly property bool wantsProximity: proximityAvailable && Settings.islandProximity && ((typeof restMode !== "undefined" ? restMode : Settings.islandRest) === "minimal" || tucked || ((typeof restMode !== "undefined" ? restMode : Settings.islandRest) === "auto" && restRow.compact) || near) && !hovered
            property bool proximitySubscribed: false
            property bool pointerReady: false
            function syncPointerRequest() {
                if (!pointerReady) return;
                if (wantsProximity === proximitySubscribed) return;
                proximitySubscribed = wantsProximity;
                if (proximitySubscribed) Pointer.want(); else Pointer.unwant();
            }
            onWantsProximityChanged: { zoneHits = 0; syncPointerRequest(); }
            onProximityAvailableChanged: if (!proximityAvailable) near = false
            // (A helper: this window already has its own onCompleted.)
            QtObject {
                Component.onCompleted: { win.pointerReady = true; win.syncPointerRequest(); }
                Component.onDestruction: { win.pointerReady = false; if (win.proximitySubscribed) { win.proximitySubscribed = false; Pointer.unwant(); } }
            }
            readonly property var monGeo: monitor && monitor.lastIpcObject ? monitor.lastIpcObject : ({})
            readonly property real localX: Pointer.x - (monGeo.x || 0)
            readonly property real localY: Pointer.y - (monGeo.y || 0)
            readonly property bool onThisScreen: localX >= 0 && localX < screen.width && localY >= 0 && localY < screen.height
            // The island's width as it rests, kept while nearing or hovering has
            // it showing more: the zone and the edge strip are measured from this.
            property real zoneW: restW
            function keepZone() { if (!near && !hovered) zoneW = restW; }
            onRestWChanged: keepZone()
            onNearChanged: keepZone()
            function inZone(slack) {
                return onThisScreen && Proximity.inZone(localX - screen.width / 2, localY, zoneW, restH + top, slack);
            }
            // On a capsule beside the island or its card, within 10 px of one, or
            // coming up under one inside the zone: that is where the pointer is going.
            // It neither brings the island's details out nor lets them fold, so
            // nothing moves under a hand that has arrived or is arriving.
            readonly property real splitX: localX - (screen.width - width) / 2
            readonly property bool onCapsule: onThisScreen && (split.hitAt(splitX, localY, 10) || split.cardAt(splitX, localY) || (split.laneAt(splitX, 10) && inZone(20)))
            property int zoneHits: 0
            property bool nearHeld: false
            function holdNear() { near = false; zoneHits = 0; nearHeld = true; }
            Connections { target: Notifs; function onCenterOpenChanged() { if (!Notifs.centerOpen) win.holdNear(); } }
            Connections {
                target: Pointer
                function onTChanged() {
                    if (!win.wantsProximity) { win.zoneHits = 0; return; }
                    if (win.nearHeld) {
                        if (win.inZone(20) || win.hovered) return;
                        win.nearHeld = false;
                    }
                    // Reaching (resting near it, or heading up at it under
                    // 1100 px/s), not passing by: services/proximity.js.
                    if (win.onCapsule) { win.zoneHits = 0; if (win.near) nearOff.stop(); return; }
                    if (win.inZone(win.near ? 20 : 0) && (win.near || Proximity.reaching(Pointer))) {
                        win.zoneHits++;
                        if (win.near) nearOff.stop();
                        else if (win.zoneHits >= 2) { nearOff.stop(); win.near = true; }
                    } else {
                        win.zoneHits = 0;
                        if (win.near && !win.hovered && !nearHover.hovered && !nearOff.running) win.fold(Proximity.foldDelay(Pointer));
                    }
                }
            }
            // Shown by nearing, the island grows only once the pointer comes
            // down onto it, not while it rests on the screen's edge.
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
                    return JSON.stringify({ tucked: win.tucked, outNow: win.outNow, near: win.near, hovered: win.hovered, grown: win.grown, full: win.full,
                        panelHere: win.panelHere, notchMenuOpen: win.notchMenuOpen, menuArmed: win.menuArmed, bannerHere: win.bannerHere, peekHere: win.peekHere, deviceHere: win.deviceHere,
                        peek: Island.peek && Island.peekScreen === win.screenName, activity: restRow.activity, missedUrgent: Notifs.missedUrgent,
                        wantsProximity: win.wantsProximity, nearHover: nearHover.hovered, frameHover: frameHover.hovered, slopHover: slopHover.hovered,
                        overPills: win.overPills, compact: restRow.compact, menus: win.menus, nearOff: nearOff.running, zoneHits: win.zoneHits,
                        pointer: [Pointer.x, Pointer.y, Math.round(Pointer.speed), Pointer.wanted], inZone: win.inZone(20),
                        peekGeom: peekLoader.item ? peekLoader.item.geom() : null, frameH: frame.height, bodyH: body.height,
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
                const h = frameHover.hovered || notchBandArea.containsMouse || notchMenuBandArea.containsMouse || (hovered && slopHover.hovered);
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
                    if (win.hovered && !win.grown && Proximity.crossing(aim.vx() * 1000, aim.vy() * 1000)) { restart(); return; }
                    // Now Playing only from the music's own parts (its art and
                    // waveform, MusicTap); resting on T3 or a dot in between
                    // opened the music too.
                    if (win.hovered && win.holdCompact && restRow.activity === "media" && restRow.musicHovered && !win.panelHere && !win.notchMenuOpen && !win.pushed) { Island.preview("media", win.screenName); return; }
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
            // A previewed panel (Now Playing from the music's art) folds when you leave.
            Timer { id: previewOut; interval: Theme.hoverLeaveMs; onTriggered: if (!win.hovered && win.panelHere && Island.previewing && win.menus === 0) Island.close() }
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
                if (isl && isl.width > 0) { flyFrom = isl.mapToItem(body, 0, 0); flySize = isl.size || 15; }
                const a = calClock.mapToItem(body, 0, 0);
                const k = Math.max(0, Math.min(1, pv.value));
                flyer.x = flyFrom.x + (a.x - flyFrom.x) * k;
                flyer.y = flyFrom.y + (a.y - flyFrom.y) * k;
                const s0 = flySize / flyer.size;
                flyer.scale = s0 + (1 - s0) * k;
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
            // Springs included, so the card can finish folding before the
            // window drops back under the film.
            // Over a fullscreen window only for that moment: a card, a peek, a
            // warning, a device — and an agent asking you (Moments.allowed), unless
            // Settings → fullscreen notifications is off.
            readonly property bool askingMoment: agentMoment && !!Moments.now && (!!Moments.now.sticky || !!Moments.now.asks) && (Settings.notifFullscreen || "important") === "important"
            readonly property string voxScreen: DictationLive.screen === "" ? "" : (Screens.present(DictationLive.screen) ? DictationLive.screen : Screens.focusedName)
            readonly property bool voxHere: DictationLive.inIsland && (voxScreen === "" || voxScreen === screenName)
            readonly property bool voxWords: voxHere && DictationLive.wordsHere(screenName) && restRow.activity === "vox" && !panelHere && !notchMenuOpen && !grown && !cardHere
            Spring { id: wv; tier: win.voxWords ? win.grow : win.shrink; epsilon: 0.001; target: win.voxWords ? 1 : 0 }
            readonly property real voxWordsH: voxWords && voxWordsLoader.item ? voxWordsLoader.item.implicitHeight : 0
            readonly property bool overFilm: screenFullscreen && (panelHere || notchMenuOpen || mv.value > 0.01 || (filmRest && sh.value > sh.epsilon) || cardHere || askingMoment || voxHere || nv.value > 0.01 || bv.value > 0.01 || dv.value > 0.01 || wv.value > 0.01)
            property real pull: 0
            property bool committing: false
            property bool pushed: false
            Behavior on pull { enabled: !win.menuTracking && !pushDrag.active && !win.committing && !win.glanceDragging && !win.panelTracking && !cardWheelLet.running; NumberAnimation { duration: Theme.settleMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            function rubber(d, dim) { return d * dim * 0.55 / (dim + 0.55 * d); }
            function pushBack(v) {
                committing = true;
                sh.value = sh.value - pull;
                sh.velocity = Math.min(0, v || 0);
                pull = 0;
                committing = false;
                pushed = true;
                Alerts.held = false; Notifs.peekHeld = false; Moments.cardHeld = false;
                if (bannerHere) Alerts.dismiss();
                else if (peekHere) Notifs.dropPeek();
                else if (deviceHere) Moments.dropCard();
            }
            property bool panelTracking: false
            function panelPull(up) {
                panelTracking = true;
                pull = PanelSwipe.pullFor(up, sh.value);
            }
            function panelLet(vy) {
                panelTracking = false;
                if (!panelHere || !PanelSwipe.closes(pull, vy, Theme.swipeThreshold, Theme.swipeFlick)) { pull = 0; return false; }
                committing = true;
                sh.value = sh.value - pull;
                sh.velocity = Math.min(0, vy * 1000);
                pull = 0;
                committing = false;
                Island.close();
                return true;
            }
            property var foldTail: null
            function foldedByWheel() {
                foldTail = Flick.folded(Date.now(), 1);
                foldTailEnd.restart();
            }
            Timer { id: foldTailEnd; interval: Flick.TAIL_GAP_MS; onTriggered: win.foldTail = null }
            function resetPanelDrag() {
                const had = panelTracking;
                panelTracking = false;
                if (had) pull = 0;
            }
            property bool menuTracking: false
            function menuPull(up) {
                menuTracking = true;
                pull = PanelSwipe.pullFor(up, sh.value);
            }
            function menuLet(vy) {
                menuTracking = false;
                if (!notchMenuOpen || !PanelSwipe.closes(pull, vy, Theme.swipeThreshold, Theme.swipeFlick)) { pull = 0; return false; }
                committing = true;
                sh.value = sh.value - pull;
                sh.velocity = Math.min(0, vy * 1000);
                pull = 0;
                committing = false;
                Island.closeNotchMenu();
                return true;
            }
            function resetMenuDrag() {
                const had = menuTracking;
                menuTracking = false;
                if (had) pull = 0;
            }
            // Pulled down on the glance (IslandGlance): the shape stretches with
            // the pointer, damped (it hangs from the edge). Let go far or fast
            // enough and it opens into everything from where it is, at the
            // pointer's speed (the stretch handed to the height spring, as
            // pushBack does); short of that it springs back. Up folds it away,
            // the way it came.
            property bool glanceDragging: false
            function glancePull(dy) {
                glanceDragging = true;
                if (hoverFull) pull = PanelSwipe.pullFor(-dy, Math.max(0, sh.value - restH));
                else pull = dy > 0 ? -rubber(dy, 90) : rubber(-dy, 40);
            }
            function glanceRelease(dy, v) {
                glanceDragging = false;
                const folds = !(dy > 28 || v > Theme.swipeFlick) && (dy < -18 || v < -Theme.swipeFlick);
                if (dy > 28 || v > Theme.swipeFlick) {
                    committing = true;
                    sh.value = sh.value - pull;
                    sh.velocity = Math.max(0, v * 1000);
                    pull = 0;
                    committing = false;
                    full = true;
                } else if (dy < -18 || v < -Theme.swipeFlick) {
                    committing = true;
                    sh.value = Math.max(restH, sh.value - pull);
                    sh.velocity = Math.min(0, v * 1000);
                    pull = 0;
                    committing = false;
                    pushed = true;
                    grown = false;
                } else pull = 0;
                return folds;
            }
            property real glanceWheelUp: 0
            property real glanceWheelV: 0
            property int glanceWheelSeq: 0
            readonly property Fling glanceWheelFling: Fling {}
            function resetGlanceWheel() {
                glanceWheelLet.stop();
                const had = glanceDragging || glanceWheelUp !== 0;
                glanceWheelUp = 0;
                glanceWheelV = 0;
                glanceWheelFling.reset();
                glanceDragging = false;
                if (had) pull = 0;
            }
            Timer {
                id: glanceWheelLet
                interval: 80
                onTriggered: {
                    if (!win.grown || win.panelHere || win.glanceWheelSeq !== win.glanceSeq) { win.resetGlanceWheel(); return; }
                    const d = -win.glanceWheelUp, v = win.glanceWheelV;
                    win.glanceWheelUp = 0;
                    win.glanceWheelV = 0;
                    if (win.glanceRelease(d, v)) win.foldedByWheel();
                }
            }
            function glanceWheel(up) {
                if (!grown || panelHere) return;
                if (!glanceDragging) {
                    if (up === 0 || (hoverFull && up < 0)) return;
                    glanceWheelUp = 0;
                    glanceWheelFling.reset();
                }
                glanceWheelSeq = glanceSeq;
                glanceWheelUp = hoverFull ? Math.max(0, glanceWheelUp + up) : glanceWheelUp + up;
                glanceWheelFling.add(0, -glanceWheelUp);
                glanceWheelV = glanceWheelFling.vy();
                glancePull(-glanceWheelUp);
                glanceWheelLet.restart();
            }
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
            readonly property real bannerH: bannerHere && alertLoader.item ? alertLoader.item.implicitHeight : 72
            readonly property real targetW: panelHere ? panelSize.width : notchMenuOpen ? menuSize.width : grown ? hoverSize.width : bannerHere ? Theme.cardW : peekHere ? Theme.cardW : deviceHere ? deviceLoader.cardW : voxWords ? Math.max(restRow.implicitWidth + 32, Theme.cardW) : restRow.implicitWidth + 32
            readonly property bool filmRest: screenFullscreen && !panelHere && !notchMenuOpen && !grown && !cardHere && !askingMoment && !voxHere && !Activities.micInUse && !Activities.camInUse
            readonly property real cardH: deviceLoader.item ? Math.min(maxWinH - 40, Math.max(84, deviceLoader.item.implicitHeight)) : 84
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

            // ── Data the parts share ─────────────────────────────────────
            readonly property int activeWs: monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : 1
            // The special (scratchpad) workspace open on this monitor, from Hyprland's events.
            property string special: ""
            Connections {
                target: Hyprland
                function onRawEvent(event) {
                    if (event.name !== "activespecial") return;
                    const [ws, mon] = event.data.split(",");
                    if (mon === win.screenName) win.special = ws || "";
                }
            }
            readonly property var mine: Hyprland.workspaces.values.filter(w => w.id > 0 && w.monitor === monitor)
            // kuwai gives each screen its own block of ten (laptop 1–10, the Acer
            // 11–20, …) and publishes it (Island.wsBases). Until it has, a guess
            // from the workspaces on this screen.
            readonly property int wsBlock: {
                const known = Island.wsBases[screenName];
                if (known !== undefined) return Math.floor(known / 10);
                if (screenName.startsWith("eDP")) return 0;
                const counts = {};
                for (const w of mine) { const b = Math.floor((w.id - 1) / 10); if (b > 0) counts[b] = (counts[b] || 0) + 1; }
                let best = 1, n = -1;
                for (const b in counts) if (counts[b] > n) { n = counts[b]; best = Number(b); }
                return best;
            }
            readonly property int wsBase: wsBlock * 10
            // The focused screen's island is "on" (where your keys act); the others are quieter.
            readonly property bool focusedHere: screenName === Screens.focusedName
            // The window this screen is showing: the focused window when it's
            // here, else the one you used last on this screen's workspace.
            readonly property var screenWin: {
                const a = Hyprland.activeToplevel;
                if (focusedHere && a && a.workspace && a.workspace.id === activeWs) return a;
                const here = Hyprland.toplevels.values.filter(t => t.workspace && t.workspace.id === activeWs && t.workspace.name !== "special:minimized");
                if (!here.length) return null;
                const rank = t => { const i = Switcher.mru.indexOf(t.address); return i < 0 ? 1e6 : i; };
                return here.slice().sort((x, y) => rank(x) - rank(y))[0];
            }
            // How many pills: this screen's 1…N, N = the larger of the minimum
            // (Settings.workspaceCount), the highest one in use and the current
            // one. Desktops: in use on any screen.
            readonly property var deskCount: {
                const count = {};
                if (!Island.desktops) return count;
                for (const w of Hyprland.workspaces.values) if (w.id > 0) { const n = (w.id - 1) % 10 + 1; count[n] = (count[n] || 0) + (w.toplevels ? w.toplevels.values.length : 0); }
                return count;
            }
            readonly property int wsNeed: {
                const inBlock = id => id > wsBase && id <= wsBase + 10;
                let n = Settings.workspaceCount;
                if (inBlock(activeWs)) n = Math.max(n, activeWs - wsBase);
                if (Island.desktops) { for (const k in deskCount) if (deskCount[k] > 0) n = Math.max(n, Number(k)); }
                else for (const w of mine) if (inBlock(w.id) && w.toplevels && w.toplevels.values.length > 0) n = Math.max(n, w.id - wsBase);
                return Math.min(10, n);
            }
            // The row grows at once but shrinks back only after a pause, and not
            // while you're on the island: it doesn't jump around under you.
            property int wsHeld: 0
            onWsNeedChanged: { if (wsNeed > wsHeld) wsHeld = wsNeed; wsShrink.restart(); }
            Timer { id: wsShrink; interval: 2500; onTriggered: { if (win.hovered) restart(); else win.wsHeld = win.wsNeed; } }
            readonly property int wsShown: Math.max(wsNeed, wsHeld)
            // Desktops (kuwai `desktops`): one row, the same on every screen.
            readonly property var deskList: {
                if (!Island.desktops) return null;
                const out = [];
                for (let i = 1; i <= wsShown; i++) out.push({ id: wsBase + i, desktop: i, guest: false, windows: deskCount[i] || 0, used: (deskCount[i] || 0) > 0 });
                return out;
            }
            // Workspaces from another screen's block that ended up here (an
            // unplugged monitor) follow after a gap, hollow.
            readonly property var wsList: deskList || (function() {
                const base = wsBase;
                const inBlock = id => id > base && id <= base + 10;
                const used = mine.filter(w => w.toplevels && w.toplevels.values.length > 0).map(w => w.id);
                const out = [];
                for (let i = 1; i <= wsShown; i++) out.push({ id: base + i, guest: false });
                const guests = used.concat([activeWs]).filter(id => id > 0 && !inBlock(id));
                for (const id of [...new Set(guests)].sort((a, b) => a - b)) out.push({ id: id, guest: true });
                return out;
            })()
            // The other screens, for the small dots beside the pills: what each
            // one shows and what's open there, on the side it sits (a screen to
            // the left of this one, left of the pills). A click goes there.
            // Desktops switch together, so there's nothing to show.
            readonly property var others: {
                if (Island.desktops || !modelData) return [];
                const out = [];
                for (const s of Quickshell.screens) {
                    if (!s || s.name === screenName) continue;
                    const hm = Hyprland.monitorFor(s);
                    if (!hm) continue;
                    const act = hm.activeWorkspace ? hm.activeWorkspace.id : 0;
                    const list = Hyprland.workspaces.values
                        .filter(w => w.id > 0 && w.monitor === hm && (w.id === act || (w.toplevels && w.toplevels.values.length > 0)))
                        .sort((a, b) => a.id - b.id)
                        .map(w => ({ id: w.id, on: w.id === act, windows: w.toplevels ? w.toplevels.values.length : 0 }));
                    if (!list.length) continue;
                    const make = ((hm.lastIpcObject || {}).make || "").split(" ")[0];
                    out.push({ screen: s.name, label: s.name.startsWith("eDP") ? "Laptop" : (make || s.name), x: s.x, left: s.x < modelData.x, list: list });
                }
                return out.sort((a, b) => a.x - b.x);
            }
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
                    hovered: win.hovered, panel: win.panelHere, grown: win.grown, stale: win.mediaPauseStale })
                onTriggered: win.detachMedia()
            }
            onPlayerChanged: if (!player) mediaDetached = false
            onMediaDetachedChanged: if (mediaDetached) split.musicHiddenKey = ""
            onMediaPauseStaleChanged: if (mediaPauseStale) mediaDetached = false
            onSplitOnChanged: if (!splitOn) win.mediaDetached = false
            readonly property bool mediaPauseStale: restRow.pauseStale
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
                running: !Saver.locked && !Saver.screensOff; repeat: true; triggeredOnStart: true
                function next() { return Settings.showSeconds ? 1000 - (Date.now() % 1000) + 5 : 60000 - (Date.now() % 60000) + 20; }
                interval: 1000
                onTriggered: { win.now = new Date(); interval = next(); }
            }
            Connections {
                target: Settings
                function onShowSecondsChanged() { win.now = new Date(); clockTick.interval = clockTick.next(); clockTick.restart(); }
            }

            Component { id: calendarPanel; CalendarPanel {} }
            Component { id: powerPanel; PowerPanel {} }
            Component { id: launcherPanel; LauncherPanel {} }
            Component { id: settingsPanel; SettingsPanel {} }
            Component { id: systemPanel; SystemPanel {} }
            Component { id: themePanel; ThemePanel {} }
            Component { id: keysPanel; KeysPanel {} }
            Component { id: switcherPanel; SwitcherPanel {} }
            Component { id: updatesPanel; UpdatesPanel {} }
            Component { id: mediaPanel; MediaPanel {} }
            Component { id: timerPanel; TimerPanel {} }
            Component { id: cleanupPanel; CleanupPanel {} }
            Component { id: agentsPanel; AgentsPanel {} }
            Component { id: usagePanel; UsagePanel {} }
            Component { id: centerPanel; CenterPanel {} }
            Component { id: welcomePanel; WelcomePanel {} }
            Component { id: readPanel; ReadPanel {} }
            Component { id: meetingPanel; MeetingPanel {} }
            Component { id: dictationPanel; DictationPanel {} }
            Component { id: commandsPanel; Loader { focus: true; source: "CommandsPanel.qml" } }
            Component { id: kuraPanel; KuraPanel {} }

            Item {
                id: shadowBox
                x: frame.x + win.ear
                y: frame.y
                width: win.shapeW
                height: frame.height
            }
            Elevation {
                target: shadowBox
                visible: frame.visible && frame.opacity > 0.01 && shadowBox.height > 2
                radius: Math.min(frame.height / 2, 30)
                strength: frame.visible ? (0.25 + 0.75 * Math.max(m.value, pv.value, mv.value)) * frame.opacity : 0
            }
            Item {
                id: slop
                x: frame.x - 8; y: 0
                width: frame.width + 16; height: frame.y + frame.height + 8
                HoverHandler { id: slopHover; onHoveredChanged: win.syncHover() }
                PointHandler {
                    acceptedButtons: Qt.AllButtons
                    onActiveChanged: {
                        if (!active || frameHover.hovered) return;
                        if (win.panelHere) Island.close();
                        else if (win.notchMenuOpen) Island.closeNotchMenu();
                        else if (split.pinnedHoverKind !== "") split.closeHoverCard();
                        win.hovered = false;
                        win.syncHover();
                    }
                }
            }
            // The split island: what else is going on, in floating capsules
            // either side of the island at rest (under it, so they bud out
            // from beneath its edges).
            IslandSplit {
                id: split
                anchors.fill: parent
                bar: win
                leftEdge: frame.x + win.ear - voxSat.room
                rightEdge: frame.x + frame.width - win.ear + recSat.room
                topY: win.top
                h: win.restH
                activity: restRow.activity
                // Not over a film: lifted for a moment, the island alone comes up.
                atRest: win.showBar && win.outNow && !Saver.showing && !Saver.locked && !Saver.screensOff && !win.screenFullscreen
                        && !win.panelHere && !win.notchMenuOpen && !win.grown && !win.bannerHere && !win.peekHere && !win.deviceHere
                        && restRow.opacity > 0.01
            }
            GooBridge {
                id: capsuleJoin
                readonly property Item pill: {
                    for (const p of split.pills) if (p && p.visible && p.pullP > 0.01) return p;
                    return null;
                }
                readonly property real pad: Theme.s5
                readonly property real x0: pill ? Math.min(frame.x, pill.x) - pad : 0
                x: x0
                width: pill ? Math.max(frame.x + frame.width, pill.x + pill.width) + pad - x0 : 1
                height: pill ? Math.max(frame.y + frame.height, pill.y + pill.height) + pad : 1
                bridge: pill ? pill.pullP : 0
                held: !!pill && pill.pullArmed
                notch: Qt.rect(frame.x - x0, frame.y, frame.width, frame.height)
                radius: win.notch ? win.shapeRadius : Math.min(frame.height / 2, 30)
                ear: win.notch ? win.ear : 0
                full: win.notch ? 0 : 1
                blob: pill ? Qt.rect(pill.x - x0, pill.y, pill.width, pill.height) : Qt.rect(0, 0, 0, 0)
                blobRadius: Math.min(split.ph * 0.42, Theme.r3)
                fill: Theme.glassIsland
                edge: Theme.edge(1)
            }
            DictationSatellite {
                id: voxSat
                bar: win
                shown: win.voxSplit
                warn: win.voxStage.warn
                seat: win.voxSeat
                edge: frame.x
                topY: win.top
                h: win.restH
                under: frame.y + frame.height
                moving: !Saver.showing && !Saver.locked && !Saver.screensOff
            }
            RecordSatellite {
                id: recSat
                objectName: "recordSatellite"
                bar: win
                shown: win.recOut
                seat: win.recSeat
                edge: frame.x + frame.width
                topY: win.top
                h: win.restH
                under: frame.y + frame.height + (voxSat.out && win.voxSeat === "below" ? voxSat.ph + voxSat.gap : 0)
                moving: !Saver.showing && !Saver.locked && !Saver.screensOff
            }
            Item {
                id: panelWheelMask
                visible: ((win.panelHere && win.panelTracking) || (win.grown && win.glanceDragging)) && frame.visible
                x: frame.x + win.ear
                y: 0
                width: win.shapeW
                height: win.top + Math.max(frame.height, sh.value)
            }
            Item {
                id: menuWheelMask
                visible: win.notchMenuOpen && win.menuTracking && frame.visible
                x: frame.x + win.ear
                y: 0
                width: win.shapeW
                height: win.top + Math.max(frame.height, sh.value)
            }
            MouseArea {
                id: foldTailCatch
                anchors.fill: parent
                z: 900
                enabled: win.foldTail !== null
                acceptedButtons: Qt.NoButton
                hoverEnabled: false
                onWheel: wheel => {
                    const devType = wheel.device ? wheel.device.type : 0;
                    const touch = PanelSwipe.isTouchpadWheel(devType, wheel.pixelDelta.y, wheel.pixelDelta.x, wheel.phase, wheel.angleDelta.y, wheel.angleDelta.x);
                    if (!touch) { wheel.accepted = false; return; }
                    const phased = wheel.phase !== Qt.NoScrollPhase;
                    const up = PanelSwipe.wheelUpDelta(wheel.pixelDelta.y, wheel.angleDelta.y, wheel.inverted, SessionState.trackpadNatural, phased, true);
                    const r = Flick.swallow(win.foldTail, Date.now(), up, wheel.phase);
                    win.foldTail = r.tail;
                    if (r.tail) foldTailEnd.restart();
                    else foldTailEnd.stop();
                    wheel.accepted = r.swallow;
                }
            }
            Item {
                id: frame
                // Under the screensaver nothing here is seen: hidden, its
                // spinners and waveforms stop drawing frames.
                visible: !Saver.showing && !Saver.locked && !Saver.screensOff
                width: win.shapeW + win.ear * 2
                height: Math.max(0, sh.value - win.pull)
                x: Math.round((win.width - width) / 2)
                y: win.top
                // Without the bar it is only there for a panel: it fades in as it grows.
                opacity: (win.showBar ? (win.outNow ? 1 : 0) : Math.max(0, Math.min(1, Math.max(pv.value, mv.value, bv.value, nv.value, dv.value) * 2.5)))
                         * (win.filmRest ? Math.max(0, Math.min(1, sh.value / Math.max(1, win.restH))) : 1)
                Behavior on opacity { enabled: win.tucked || !win.outNow; NumberAnimation { duration: win.outNow ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

                HoverHandler {
                    id: frameHover
                    onHoveredChanged: { aim.reset(); win.syncHover(); }
                    // Where the pointer is heading while over the island (the last
                    // 100 ms): only while the island hasn't grown, which is when it is asked.
                    onPointChanged: if (hovered && !win.grown) aim.add(point.position.x, point.position.y)
                }
                DropArea {
                    id: notchDrop
                    anchors.fill: parent
                    keys: ["text/uri-list"]
                    onEntered: drag => dropShelf.dragEnter(drag.urls, drag.hasText ? drag.text : "")
                    onExited: dropShelf.dragLeave()
                    onDropped: drop => { if (dropShelf.dropped(drop.urls, drop.hasText ? drop.text : "", "keep")) drop.acceptProposedAction(); }
                }
                Item {
                    id: dropReach
                    readonly property var staged: Island.dragStage && Island.dragStage.kind && (!Island.dragStage.screen || Island.dragStage.screen === win.screenName) ? Island.dragStage : null
                    readonly property bool hot: notchDrop.containsDrag || staged !== null
                    readonly property real liveX: notchDrop.containsDrag ? notchDrop.drag.x : staged ? Number(staged.x) || frame.width / 2 : -1
                    property real heldX: frame.width / 2
                    onLiveXChanged: if (liveX >= 0) heldX = liveX
                    readonly property real dragY: notchDrop.containsDrag ? notchDrop.drag.y : staged ? Number(staged.y) || 0 : 0
                    readonly property real dropW: Theme.sp(Theme.s5 + Theme.s3)
                    readonly property real dropH: Theme.sp(Theme.s4 + Theme.s1)
                    readonly property real lean: Math.max(0, Math.min(1, dragY / Math.max(1, frame.height)))
                    readonly property real pad: Theme.s5 * 2
                    anchors.fill: parent
                    z: 900
                    Spring { id: reachS; tier: Theme.springModerate; epsilon: 0.002; target: dropReach.hot ? 1 : 0 }
                    Spring {
                        id: reachX
                        tier: Theme.springFast
                        epsilon: 0.3
                        target: Math.max(win.ear + dropReach.dropW / 2, Math.min(frame.width - win.ear - dropReach.dropW / 2, dropReach.heldX))
                        Component.onCompleted: settle()
                    }
                    LiquidRim {
                        x: -dropReach.pad
                        width: frame.width + dropReach.pad * 2
                        height: frame.height + dropReach.pad
                        spread: dropReach.pad
                        ear: win.notch ? win.ear : 0
                        radius: win.notch ? win.shapeRadius : Math.min(frame.height / 2, 30)
                        full: win.notch ? 0 : 1
                        strength: 0
                        glow: reachS.value
                        tint: Theme.accent
                    }
                    GooBridge {
                        x: -dropReach.pad
                        width: frame.width + dropReach.pad * 2
                        height: frame.height + dropReach.pad * 2
                        decorative: false
                        dropHot: dropReach.hot
                        bridge: reachS.value
                        blobOwn: 1
                        notch: Qt.rect(dropReach.pad, 0, frame.width, frame.height)
                        radius: win.notch ? win.shapeRadius : Math.min(frame.height / 2, 30)
                        ear: win.notch ? win.ear : 0
                        full: win.notch ? 0 : 1
                        readonly property real bw: dropReach.dropW * Math.max(0, Math.min(1, reachS.value))
                        readonly property real bh: dropReach.dropH * Math.max(0, Math.min(1, reachS.value))
                        blob: Qt.rect(dropReach.pad + reachX.value - bw / 2, frame.height + Theme.s2 * (0.5 + 0.5 * dropReach.lean) * reachS.value, bw, bh)
                        blobRadius: bh / 2
                        fill: Qt.rgba(0, 0, 0, 0.94)
                        edge: Qt.alpha(Theme.accent, 0.8)
                    }
                }
                Fling { id: aim }
                Item {
                    id: notchBand
                    objectName: "notchBand"
                    visible: win.panelHere
                    z: 800
                    width: Math.max(win.zoneW, Theme.sp(140))
                    height: win.backH > 0 ? win.top + Theme.s2 + 2 : Math.max(Theme.sp(18), win.top + Theme.s4)
                    x: Math.round((frame.width - width) / 2)
                    y: -win.top
                    MouseArea {
                        id: notchBandArea
                        readonly property bool screenEdge: true
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: win.syncHover()
                        onClicked: Island.close()
                    }
                    Tip { text: "Click to close"; shown: notchBandArea.containsMouse; below: true }
                    Accessible.role: Accessible.Button
                    Accessible.name: "Close " + Island.titleOf(win.shownPanel)
                    Accessible.onPressAction: Island.close()
                }
                Item {
                    id: notchMenuBand
                    visible: win.notchMenuOpen && !win.panelHere
                    z: 800
                    width: Math.max(win.zoneW, Theme.sp(140))
                    height: Math.max(Theme.sp(14), win.top + Theme.s3)
                    x: Math.round((frame.width - width) / 2)
                    y: -win.top
                    MouseArea {
                        id: notchMenuBandArea
                        readonly property bool screenEdge: true
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: win.syncHover()
                        onClicked: Island.closeNotchMenu()
                    }
                    Accessible.role: Accessible.Button
                    Accessible.name: "Close island menu"
                    Accessible.onPressAction: Island.closeNotchMenu()
                }
                // The island holds the notch, its cards and panels; each names itself
                // (a card's right-click push-back is its own Dismiss there).
                Accessible.role: Accessible.Grouping
                Accessible.name: "Island"
                DragHandler {
                    id: pushDrag
                    enabled: win.cardHere
                    target: null
                    xAxis.enabled: false
                    property real from: 0
                    readonly property Fling fling: Fling {}
                    onCentroidChanged: {
                        if (!active) return;
                        const dy = centroid.scenePosition.y - centroid.scenePressPosition.y;
                        fling.add(0, dy);
                        const up = pushDrag.from - dy;
                        win.pull = up > 0 ? Math.min(up, sh.value) : -win.rubber(-up, 30);
                    }
                    onActiveChanged: {
                        if (active) { from = Math.max(0, win.pull); fling.reset(); return; }
                        if (!win.cardHere) { win.pull = 0; return; }
                        const v = fling.vy();
                        if (v < Theme.swipeFlick && (win.pull >= Theme.swipeThreshold || v < -Theme.swipeFlick)) { win.pushBack(v * 1000); return; }
                        // Pulled down on a notification: open it to read (the
                        // whole message, Reply). This handler owns the card's
                        // drag, so the peek's own pull never saw it.
                        // Two steps (NotifPeek): the preview, then the reader; a fast pull goes straight there.
                        if (win.pull < -10 && win.peekHere && Notifs.peek) {
                            if (Notifs.peekExpanded || centroid.velocity.y > 900) Notifs.readInIsland(Notifs.peek);
                            else Notifs.expandPeek();
                        }
                        win.pull = 0;
                    }
                }
                // The assistant just finished (its edge green) or is at work:
                // pull the notch down and it opens on that chat, grown out of here.
                DragHandler {
                    enabled: !win.cardHere && win.assistHere && Island.panel === ""
                    target: null
                    xAxis.enabled: false
                    onActiveChanged: {
                        if (active) return;
                        const dy = centroid.scenePosition.y - centroid.scenePressPosition.y;
                        if (dy < 24 && centroid.velocity.y < 600) return;
                        const d = OllamaService.bgDone;
                        OllamaService.openSession(d ? d.sessionId : (OllamaService.streaming ? OllamaService.draftSessionId : ""));
                    }
                }
                Timer {
                    id: cardWheelLet
                    interval: 80
                    onTriggered: {
                        if (!win.cardHere) { cardWheel.sum = 0; return; }
                        if (win.pull >= Theme.swipeThreshold * 0.65) { win.pushBack(-600); win.foldedByWheel(); }
                        else win.pull = 0;
                        cardWheel.sum = 0;
                    }
                }
                MouseArea {
                    id: cardWheel
                    anchors.fill: parent
                    enabled: win.cardHere
                    acceptedButtons: Qt.NoButton
                    hoverEnabled: false
                    property real sum: 0
                    onEnabledChanged: if (!enabled) {
                        cardWheelLet.stop();
                        sum = 0;
                        if (!win.panelTracking && !win.menuTracking && !win.glanceDragging && !pushDrag.active) win.pull = 0;
                    }
                    onWheel: wheel => {
                        const devType = wheel.device ? wheel.device.type : 0;
                        const touch = PanelSwipe.isTouchpadWheel(devType, wheel.pixelDelta.y, wheel.pixelDelta.x, wheel.phase, wheel.angleDelta.y, wheel.angleDelta.x);
                        if (!touch) { wheel.accepted = false; return; }
                        const phased = wheel.phase !== Qt.NoScrollPhase;
                        const up = PanelSwipe.wheelUpDelta(wheel.pixelDelta.y, wheel.angleDelta.y, wheel.inverted, SessionState.trackpadNatural, phased, true);
                        if (up === 0) { wheel.accepted = sum > 0; return; }
                        sum = Math.max(0, sum + up);
                        if (sum > 0) {
                            wheel.accepted = true;
                            win.pull = PanelSwipe.pullFor(sum, sh.value);
                            cardWheelLet.restart();
                        } else {
                            wheel.accepted = false;
                            cardWheelLet.stop();
                            win.pull = 0;
                        }
                    }
                }
                TapHandler { enabled: win.cardHere; acceptedButtons: Qt.RightButton; onTapped: win.pushBack(0) }

                // The island itself: a notch, or a floating black-glass pill.
                NotchShape {
                    visible: win.notch
                    w: win.shapeW
                    h: frame.height
                    ear: win.ear
                    radius: win.shapeRadius
                    fill: Qt.rgba(0, 0, 0, 0.94)
                    expand: Math.max(pv.value, mv.value, m.value)
                    capH: win.restH
                    drawStroke: !rim.visible || rim.strength < 0.25
                    strokeLevel: rim.visible ? 1 - rim.strength / 0.25 : 1
                }
                // Liquid glass, expanded only: the rim catches the pointer.
                LiquidRim {
                    id: rim
                    width: frame.width
                    height: frame.height
                    ear: win.notch ? win.ear : 0
                    // The shape's radius unscaled: the shader applies its corner rule.
                    radius: win.notch ? win.shapeRadius : Math.min(frame.height / 2, 30)
                    full: win.notch ? 0 : 1
                    strength: Math.max(pv.value, mv.value, m.value * 0.8)
                    light: frameHover.hovered && !Theme.reduceMotion
                        ? Qt.point(frameHover.point.position.x - x, frameHover.point.position.y)
                        : Qt.point(width * 0.22, height + 90)
                }
                // Something waits on you (win.waitingCount): the rim lit in
                // the needs-you colour, with a soft halo below and beside.
                LiquidRim {
                    readonly property real reach: 16
                    x: -reach
                    width: frame.width + reach * 2
                    height: frame.height + reach
                    spread: reach
                    ear: win.notch ? win.ear : 0
                    radius: win.notch ? win.shapeRadius : Math.min(frame.height / 2, 30)
                    full: win.notch ? 0 : 1
                    strength: 0
                    glow: win.needGlow
                    tint: Theme.orange
                }
                GlassCard {
                    visible: !win.notch
                    anchors.fill: parent
                    radius: Math.min(frame.height / 2, 30)
                    tint: Qt.rgba(0, 0, 0, 0.9)
                }

                Item {
                    id: body
                    readonly property Item surfaceScrim: bodyScrim
                    x: win.ear
                    width: win.shapeW
                    height: frame.height
                    clip: true
                    opacity: 1 - 0.55 * Math.min(1, Math.max(0, win.pull) / Math.max(45, sh.value * 0.35))

                    SurfaceScrim {
                        id: bodyScrim
                        shape: win.notch ? "notch" : "glass"
                        cornerRadius: win.notch ? win.shapeRadius : Math.min(frame.height / 2, 30)
                    }

                    // The clock in flight (see "One clock, two places"): above
                    // everything in the island, placed every frame while it flies.
                    IslandClock {
                        id: flyer
                        z: 50
                        visible: win.clockFlying
                        now: win.now; size: Theme.tClock
                        rounded: false; weight: Theme.wMedium
                        color: Theme.clockInk
                        transformOrigin: Item.TopLeft
                    }

                    // ── At rest ──────────────────────────────────────────
                    // The row's width follows a spring of the same tier as
                    // the shape: its edges (and what's anchored to them) move
                    // with the notch. It took its new width at once before, so
                    // content jumped to the final layout and was clipped
                    // while the black shape caught up.
                    readonly property real restWant: win.voxWords && restRow.compact ? Math.max(restRow.implicitWidth, Theme.cardW - 32) : restRow.implicitWidth
                    Spring { id: rw; tier: body.restWant >= rw.value ? win.grow : win.shrink; epsilon: 0.3; target: body.restWant; Component.onCompleted: settle() }
                    IslandRest {
                        id: restRow
                        bar: win
                        clockHidden: win.clockFlying
                        width: Math.max(0, rw.value)
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: Math.round((win.restH - height) / 2)
                        opacity: Morph.restIn(Math.max(m.value, pv.value, mv.value, bv.value, nv.value, dv.value))
                                 * Math.max(0, Math.min(1, (frame.height / Math.max(1, win.restH) - 0.5) / 0.4))
                        visible: opacity > 0.01
                    }

                    Loader {
                        id: voxWordsLoader
                        active: win.voxWords || wv.value > 0.01
                        x: Math.round((body.width - width) / 2)
                        y: win.restH - Theme.s1
                        width: item ? item.implicitWidth : 0
                        height: item ? item.implicitHeight : 0
                        opacity: win.reveal(wv.value, win.voxWords) * restRow.opacity
                        visible: opacity > 0.01
                        sourceComponent: DictationWords {}
                    }

                    // ── The assistant, working with its panel closed ─────
                    // A light that runs along the bottom edge of the notch (Apple
                    // Intelligence's edge glow, at 2 px; no extra height): accent
                    // while it works, orange when it needs you, green for a moment when
                    // done. Expanded, the island says what it's doing.
                    Item {
                        id: assistGlow
                        readonly property var done: OllamaService.bgDone
                        readonly property color tone: done ? (done.status === "done" ? Theme.green : Theme.red)
                            : OllamaService.pendingRequest ? Theme.orange : Theme.accent
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: win.restH - 3
                        width: Math.max(0, body.width - 40)
                        height: 2
                        clip: true
                        opacity: win.assistHere ? restRow.opacity : 0
                        visible: opacity > 0.01
                        Behavior on opacity { NumberAnimation { duration: win.assistHere ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        Rectangle {
                            anchors.fill: parent
                            radius: 1
                            color: Qt.alpha(assistGlow.tone, assistGlow.done || OllamaService.pendingRequest ? 0.75 : 0.16)
                            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                        }
                        Rectangle {
                            visible: !assistGlow.done && !OllamaService.pendingRequest && !Theme.reduceMotion
                            width: parent.width * 0.4
                            height: parent.height
                            radius: 1
                            property real pos: 0
                            x: -width + pos * (parent.width + width)
                            NumberAnimation on pos {
                                running: assistGlow.visible && !assistGlow.done && !OllamaService.pendingRequest && !Saver.locked && !Saver.screensOff && !Theme.reduceMotion
                                from: 0; to: 1; duration: Theme.shimmerMs; loops: Animation.Infinite; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine
                            }
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: "transparent" }
                                GradientStop { position: 0.5; color: Theme.accent }
                                GradientStop { position: 1.0; color: "transparent" }
                            }
                        }
                    }

                    // ── Hovered ──────────────────────────────────────────
                    Loader {
                        id: glanceLoader
                        enabled: win.grown || win.glanceDragging
                        active: (win.grown && !win.hoverFull) || (m.value > 0.01 && fv.value < 0.99 && Settings.hoverView !== "full")
                        x: Math.round((body.width - width) / 2)
                        width: item ? item.implicitWidth : 460
                        height: item ? item.implicitHeight : 52
                        readonly property real k: win.reveal(m.value, win.grown)
                        // Content never shows clipped by a shape still on its
                        // way: it grows with the shape (92 % → 100 %) and
                        // appears once ~80 % of it fits (IslandBar.fitIn).
                        readonly property real fitW: win.fitIn(width, height).w
                        // Leaving the full view, the glance doesn't flash on the way down.
                        opacity: (win.grown || !win.hoverFull ? 1 : 0) * k * (win.glanceDragging || !win.grown ? 1 : win.fitIn(width, height).shown) * Math.max(0, 1 - fv.value * 2.5) * Math.max(0, 1 - Math.max(pv.value, mv.value) * 3)
                        Behavior on opacity { enabled: Theme.reduceMotion; NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        scale: win.grown || win.glanceDragging ? 0.92 + 0.08 * fitW : win.exitScale(width, height)
                        transformOrigin: Item.Top
                        visible: opacity > 0.01 || (win.glanceDragging && win.grown && !win.hoverFull)
                        sourceComponent: IslandGlance { bar: win }
                    }
                    Loader {
                        id: hoverLoader
                        enabled: (win.grown && win.hoverFull) || win.glanceDragging
                        active: (win.grown && win.hoverFull) || (m.value > 0.01 && fv.value > 0.01)
                        // Its own size, always (hoverSize is the glance's while
                        // a glance shows; the full view mustn't take it).
                        width: item ? Math.min(item.implicitWidth, win.maxWinW - 40) : 720
                        height: item ? item.implicitHeight : 148
                        x: Math.round((body.width - width) / 2)
                        readonly property real k: win.reveal(Math.min(m.value, fv.value), win.grown && win.hoverFull)
                        readonly property bool arriving: win.grown && win.hoverFull
                        opacity: k * (win.glanceDragging || !arriving ? 1 : win.fitIn(width, height).shown) * Math.max(0, 1 - Math.max(pv.value, mv.value) * 3)
                        // Reduce motion: the shape jumps, the content fades (fades only).
                        Behavior on opacity { enabled: Theme.reduceMotion; NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        scale: arriving || win.glanceDragging ? 0.92 + 0.08 * win.fitIn(width, height).w : win.exitScale(width, height)
                        transformOrigin: Item.Top
                        visible: opacity > 0.01 || (win.glanceDragging && win.grown && win.hoverFull)
                        sourceComponent: IslandHover { bar: win }
                    }

                    // ── A warning ────────────────────────────────────────
                    Loader {
                        id: alertLoader
                        enabled: win.bannerHere
                        active: win.bannerHere || bv.value > 0.01
                        x: Math.round((body.width - Theme.cardW) / 2)
                        readonly property real k: win.reveal(bv.value, win.bannerHere)
                        opacity: k * (win.bannerHere ? win.fitIn(Theme.cardW, win.bannerH).shown : 1) * Math.max(0, 1 - Math.max(m.value, pv.value, mv.value) * 3)
                        Behavior on opacity { enabled: Theme.reduceMotion; NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        scale: Theme.reduceMotion ? 1 : win.bannerHere ? 0.94 + 0.06 * win.fitIn(Theme.cardW, win.bannerH).w : win.exitScale(Theme.cardW, win.bannerH)
                        transformOrigin: Item.Top
                        visible: opacity > 0.01
                        property var keep: null
                        sourceComponent: AlertBanner { alert: Alerts.banner || alertLoader.keep; bar: win }
                        Connections { target: Alerts; function onBannerChanged() { if (Alerts.banner) alertLoader.keep = Alerts.banner; } }
                    }

                    // ── A notification that matters ──────────────────────
                    Loader {
                        id: peekLoader
                        enabled: win.peekHere
                        active: win.peekHere || nv.value > 0.01
                        x: Math.round((body.width - Math.min(Theme.cardW, body.width)) / 2)
                        width: Math.min(Theme.cardW, Math.max(body.width, 1))
                        height: body.height
                        readonly property real k: win.reveal(nv.value, win.peekHere)
                        readonly property real fit: Math.min(1, body.width / Theme.cardW)
                        opacity: k * (win.peekHere ? win.fitIn(Theme.cardW, win.peekH).shown : 1) * Math.max(0, 1 - Math.max(m.value, pv.value, mv.value, bv.value) * 3)
                        // Reduce motion: the shape jumps, the content fades (fades only).
                        Behavior on opacity { enabled: Theme.reduceMotion; NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        scale: (0.92 + 0.08 * fit) * (win.peekHere ? 1 : win.exitScale(width, win.peekH))
                        transformOrigin: Item.Top
                        visible: opacity > 0.01 && body.width > 120
                        property var keep: null
                        sourceComponent: NotifPeek { item: Notifs.peek || peekLoader.keep; bar: win }
                        Connections { target: Notifs; function onPeekChanged() { if (Notifs.peek) peekLoader.keep = Notifs.peek; } }
                    }

                    // ── A device ─────────────────────────────────────────
                    Loader {
                        id: deviceLoader
                        enabled: win.deviceHere
                        active: win.deviceHere || dv.value > 0.01
                        readonly property real cardW: alarmKind ? Theme.cardW : powerKind && item ? Math.min(win.maxWinW - 40, item.implicitWidth) : Theme.cardWNarrow
                        x: Math.round((body.width - cardW) / 2)
                        readonly property real k: win.reveal(dv.value, win.deviceHere)
                        readonly property real lift: win.deviceHere ? Math.max(0, win.pull) : 0
                        opacity: k * (win.deviceHere ? win.fitIn(cardW, win.cardH - lift).shown : 1) * Math.max(0, 1 - lift / Math.max(1, win.cardH)) * Math.max(0, 1 - Math.max(m.value, pv.value, mv.value, bv.value, nv.value) * 3)
                        transform: Translate { y: -deviceLoader.lift }
                        // Reduce motion: the shape jumps, the content fades (fades only).
                        Behavior on opacity { enabled: Theme.reduceMotion; NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        scale: Theme.reduceMotion ? 1 : win.deviceHere ? 0.94 + 0.06 * win.fitIn(cardW, win.cardH).w : win.exitScale(cardW, win.cardH)
                        transformOrigin: Item.Top
                        visible: opacity > 0.01
                        property var keep: null
                        readonly property bool alarmKind: { const c = Moments.card || keep; return !!c && ["alarm", "reminder", "timer", "meeting", "output", "update"].indexOf(c.kind || "") >= 0; }
                        readonly property bool outputKind: { const c = Moments.card || keep; return !!c && c.kind === "output"; }
                        readonly property bool powerKind: { const c = Moments.card || keep; return !!c && c.key === "power"; }
                        sourceComponent: outputKind ? outputComp : alarmKind ? alarmComp : powerKind ? powerComp : deviceComp
                        Component { id: deviceComp; DeviceCard { item: Moments.card || deviceLoader.keep; bar: win } }
                        Component { id: alarmComp; AlarmCard { item: Moments.card || deviceLoader.keep; bar: win } }
                        Component { id: powerComp; PowerCard { item: Moments.card || deviceLoader.keep; bar: win; reveal: deviceLoader.opacity } }
                        Component { id: outputComp; OutputCard { item: Moments.card || deviceLoader.keep; bar: win; reveal: deviceLoader.k } }
                        Connections { target: Moments; function onCardChanged() { if (Moments.card) deviceLoader.keep = Moments.card; } }
                    }

                    // ── A panel ──────────────────────────────────────────
                    ShaderEffectSource {
                        id: panelGhost
                        x: Math.round((body.width - width) / 2)
                        sourceItem: panelLoader
                        live: false
                        hideSource: false
                        property real show: 0
                        property string pending: ""
                        opacity: Math.max(0.002, show)
                        visible: win.panelHere || show > 0
                        NumberAnimation on show { id: ghostOut; running: false; to: 0; duration: Theme.quickMs - 10; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                        onScheduledUpdateCompleted: win.swapNow()
                    }
                    FocusScope {
                        id: panelScope
                        width: win.panelSize.width
                        height: win.panelSize.height
                        x: Math.round((body.width - width) / 2)
                        focus: win.panelHere
                        // The open panel, by name; its right-click "back" is the Back button above it.
                        Accessible.role: Accessible.Pane
                        Accessible.name: Island.titleOf(win.shownPanel)
                        readonly property bool leaving: !win.panelHere
                        enabled: !leaving
                        readonly property real k: !leaving ? Math.max(0, Math.min(1, (pv.value - 0.5) / 0.4)) : PanelSwipe.exitReveal(pv.value)
                        // Also from one panel to another (pv stays 1): the next
                        // one appears as the shape makes room for it, not clipped.
                        readonly property var fit: Morph.panelFit(win.fitIn(width, height), win.shownPanel, win.fitPanel)
                        readonly property real fitShown: win.fitIn(width, height).shown
                        onFitShownChanged: win.settleFit()
                        opacity: leaving ? k : k * (win.panelTracking ? 1 : fit.shown)
                        // Reduce motion: the shape jumps, the content fades (fades only).
                        Behavior on opacity { enabled: Theme.reduceMotion; NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        readonly property real dragK: win.panelTracking && win.pull > 0 ? Math.min(1, win.pull / Math.max(1, height)) : 0
                        scale: Theme.reduceMotion ? 1 : (leaving ? Math.min(0.95 + 0.05 * k, win.exitScale(width, height)) : 0.96 + 0.04 * k * Math.min(1, fit.w)) * (1 - 0.03 * dragK)
                        transformOrigin: Item.Top
                        visible: win.panelHere || opacity > 0.05
                        // Materialize: the content comes into focus while it drops the
                        // last few pixels out of the island, and goes back the same
                        // way. The blur layer exists only mid-transition (never at
                        // rest, so no offscreen texture while you use the panel).
                        transform: Translate { y: Theme.reduceMotion ? 0 : (panelScope.leaving ? 0 : -8) * (1 - panelScope.k) - (!panelScope.leaving && win.pull > 0 ? win.pull : 0) }
                        // Not from the keyboard: the launcher, settings and the switcher open
                        // dozens of times a day there, and a full-panel blur pass each time
                        // buys nothing at the keyed spring's speed (fade and drop remain).
                        layer.enabled: !Theme.reduceMotion && !win.keyed && panelScope.k > 0.001 && panelScope.k < 0.995
                        layer.smooth: true
                        layer.effect: MultiEffect {
                            blurEnabled: true
                            blurMax: 24
                            blur: Math.pow(1 - panelScope.k, 1.5) * 0.7
                            autoPaddingEnabled: false
                        }
                        Keys.onEscapePressed: { Island.noteKey(); Island.back(); }
                        property PanelKeys keys: PanelKeys { scope: panelScope }
                        Connections {
                            target: panelScope.Window.window
                            enabled: win.panelHere
                            function onActiveFocusItemChanged() {
                                const it = panelScope.Window.window ? panelScope.Window.window.activeFocusItem : null;
                                panelScope.keys.reveal(it);
                            }
                        }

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

                        // Back strip: where you came from, one click away.
                        Item {
                            id: backStrip
                            visible: win.shownCanBack || win.sectioned
                            width: parent.width; height: win.backH
                            // Sections (Island.sections): centred, so they stay put
                            // as the island grows; the one you're on lit (14 %),
                            // the one under the pointer 7 %, ⌥1–4 from the keys.
                            // A click switches in place (Clove's tab strip):
                            // hover would switch under a pointer passing by.
                            SectionChips {
                                id: secRow
                                visible: win.sectioned
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 10
                                model: Island.sections
                                current: win.shownPanel
                                onPicked: id => Island.switchTo(id)
                            }
                            Row {
                                id: headRow
                                readonly property real room: Math.max(0, (secRow.visible ? secRow.x - Theme.s3 : backStrip.width - Theme.s4) - x)
                                visible: !win.shownCanBack && win.sectioned
                                x: Theme.s4; y: 10
                                height: 24
                                spacing: 6
                                Label {
                                    id: headTitle
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(implicitWidth, headRow.room)
                                    elide: Text.ElideRight
                                    text: Island.titleOf(win.shownPanel)
                                    size: Theme.tBody; weight: Theme.wSemibold
                                    color: Theme.textSecondary
                                }
                                Label {
                                    readonly property string meta: panelLoader.item && panelLoader.item.headerMeta !== undefined ? panelLoader.item.headerMeta : ""
                                    readonly property real room: headRow.room - headTitle.width - headRow.spacing
                                    visible: meta !== "" && room >= Theme.s5 * 2
                                    width: Math.min(implicitWidth, room)
                                    elide: Text.ElideRight
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "·  " + meta
                                    size: Theme.tFootnote; weight: Theme.wMedium
                                    color: panelLoader.item && panelLoader.item.headerMetaTone !== undefined ? panelLoader.item.headerMetaTone : Theme.textTertiary
                                    tabular: true
                                }
                            }
                            Rectangle {
                                id: backBtn
                                visible: win.shownCanBack
                                x: 10; y: 10
                                height: Theme.sp(24); radius: Theme.r2
                                width: backRow.implicitWidth + 18
                                color: backArea.containsMouse ? Theme.wash(2) : "transparent"
                                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                                activeFocusOnTab: true
                                Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { Island.noteKey(); Island.back(); e.accepted = true; } }
                                FocusRing {}
                                Row {
                                    id: backRow
                                    anchors.centerIn: parent
                                    spacing: 4
                                    Icon { anchors.verticalCenter: parent.verticalCenter; name: "caret-left"; size: Theme.sp(Theme.glyphS); color: Theme.textSecondary }
                                    Label {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: win.shownBackLabel
                                        size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textSecondary
                                    }
                                }
                                MouseArea { id: backArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.backByPointer() }
                                Accessible.role: Accessible.Button
                                Accessible.name: "Back to " + win.shownBackLabel
                                Accessible.onPressAction: Island.back()
                            }
                            PowerModePill {
                                id: stripPower
                                readonly property bool wanted: win.sectioned && !win.shownCanBack && !!panelLoader.item && panelLoader.item.headerPower === true
                                visible: wanted && PowerMode.label !== "" && x >= (secRow.visible ? secRow.x + secRow.width + Theme.s2 : 0)
                                anchors { right: panelCloseBtn.left; rightMargin: Theme.s1; verticalCenter: panelCloseBtn.verticalCenter }
                            }
                            Ui.Button {
                                id: panelCloseBtn
                                anchors { right: parent.right; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                                kind: "quiet"
                                icon: "x"
                                label: "Close " + Island.titleOf(win.shownPanel)
                                onClicked: Island.close()
                            }
                        }
                        Loader {
                            id: panelLoader
                            property real swapIn: 1
                            opacity: swapIn
                            scale: Theme.reduceMotion ? 1 : 0.985 + 0.015 * swapIn
                            transformOrigin: Item.Top
                            SequentialAnimation {
                                id: panelIn
                                PropertyAction { target: panelLoader; property: "swapIn"; value: 0 }
                                PauseAnimation { duration: Theme.handoffMs }
                                NumberAnimation { target: panelLoader; property: "swapIn"; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                            }
                            y: win.backH
                            width: panelScope.width
                            height: panelScope.height - win.backH
                            active: (win.panelHere && win.shownPanel === Island.panel) || pv.value > 0.01
                            focus: true
                            onStatusChanged: if (status === Loader.Error && win.panelHere) { console.warn("island: the " + win.shownPanel + " panel didn't build; closing it"); Island.close(); }
                            sourceComponent: ({ calendar: calendarPanel, power: powerPanel, launcher: launcherPanel, settings: settingsPanel, system: systemPanel, theme: themePanel, keys: keysPanel, switcher: switcherPanel, updates: updatesPanel, media: mediaPanel, timer: timerPanel, agents: agentsPanel, usage: usagePanel, read: readPanel, cleanup: cleanupPanel, notifications: centerPanel, controls: centerPanel, welcome: welcomePanel, meeting: meetingPanel, dictation: dictationPanel, commands: commandsPanel, kura: kuraPanel })[win.shownPanel] || null
                            onLoaded: {
                                panelLoader.focus = true;
                                if (item && item.inStrip !== undefined) item.inStrip = win.sectioned && !Island.canBack;
                            }
                        }
                        PanelEdgeSwipe {
                            z: -1
                            bar: win
                            enabled: win.panelHere
                            width: parent.width
                            height: Math.max(win.backH, 36)
                        }
                        PanelEdgeSwipe {
                            z: -1
                            bar: win
                            enabled: win.panelHere
                            y: parent.height - height
                            width: parent.width
                            height: 36
                        }
                        PointHandler {
                            acceptedButtons: Qt.AllButtons
                            onActiveChanged: if (active && Island.previewing) Island.previewing = false
                        }
                        // Right click (anywhere a control doesn't take it) or the mouse's back button: back.
                        TapHandler {
                            acceptedButtons: Qt.RightButton | Qt.BackButton
                            onTapped: win.backByPointer()
                        }
                    }
                    FocusScope {
                        id: notchMenuScope
                        width: win.menuSize.width
                        height: win.menuSize.height
                        x: Math.round((body.width - width) / 2)
                        focus: win.notchMenuOpen && !win.panelHere
                        Accessible.role: Accessible.PopupMenu
                        Accessible.name: "Island menu"
                        readonly property bool leaving: !win.notchMenuOpen
                        enabled: !leaving
                        readonly property real k: !leaving ? win.reveal(mv.value, true) : PanelSwipe.exitReveal(mv.value)
                        opacity: leaving ? k : k * (win.menuTracking ? 1 : win.fitIn(width, height).shown) * Math.max(0, 1 - pv.value * 3)
                        Behavior on opacity { enabled: Theme.reduceMotion; NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        readonly property real dragK: win.menuTracking && win.pull > 0 ? Math.min(1, win.pull / Math.max(1, height)) : 0
                        scale: Theme.reduceMotion ? 1 : (leaving ? Math.min(0.95 + 0.05 * k, win.exitScale(width, height)) : 0.96 + 0.04 * k * Math.min(1, win.fitIn(width, height).w)) * (1 - 0.03 * dragK)
                        transformOrigin: Item.Top
                        visible: win.notchMenuOpen || opacity > 0.05
                        transform: Translate { y: Theme.reduceMotion ? 0 : (notchMenuScope.leaving ? 0 : -6) * (1 - notchMenuScope.k) - (!notchMenuScope.leaving && win.pull > 0 ? win.pull : 0) }
                        Loader {
                            id: notchMenuLoader
                            anchors.fill: parent
                            active: win.notchMenuOpen || mv.value > 0.01
                            focus: true
                            onLoaded: if (win.notchMenuOpen && item) item.forceActiveFocus()
                            sourceComponent: NotchMenu {
                                screenName: win.screenName
                                hiddenCount: win.splitHiddenCount
                                hiddenItems: split.hiddenItemsAll
                                onShowHidden: win.restoreSplit()
                                onShowOneHidden: key => split.restoreOne(key)
                                onClosed: Island.closeNotchMenu()
                            }
                        }
                    }
                    Item {
                        id: panelGrabber
                        z: 90
                        visible: (win.panelHere || win.notchMenuOpen) && body.height >= win.restH + height
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: body.height - height
                        width: Math.min(body.width - 40, 180)
                        height: Theme.s5
                        Accessible.role: Accessible.Button
                        Accessible.name: win.notchMenuOpen ? "Close island menu" : "Close panel"
                        Accessible.onPressAction: win.notchMenuOpen ? Island.closeNotchMenu() : Island.close()
                        MouseArea {
                            id: panelGrabArea
                            anchors.fill: parent
                            hoverEnabled: true
                            preventStealing: true
                            cursorShape: dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                            readonly property Fling fling: Fling {}
                            property real pressY: 0
                            property bool dragging: false
                            onPressed: mouse => {
                                pressY = mapToItem(win.contentItem, mouse.x, mouse.y).y;
                                dragging = false;
                                fling.reset();
                                fling.add(0, 0);
                            }
                            onPositionChanged: mouse => {
                                if (!pressed) return;
                                const dy = mapToItem(win.contentItem, mouse.x, mouse.y).y - pressY;
                                if (!dragging && Math.abs(dy) < 4) return;
                                dragging = true;
                                fling.add(0, dy);
                                if (win.panelHere) win.panelPull(-dy);
                                else if (win.notchMenuOpen) win.menuPull(-dy);
                            }
                            onReleased: {
                                const was = dragging;
                                dragging = false;
                                if (was) {
                                    if (win.panelHere) win.panelLet(fling.vy());
                                    else if (win.notchMenuOpen) win.menuLet(fling.vy());
                                }
                            }
                            onCanceled: {
                                const was = dragging;
                                dragging = false;
                                if (was) {
                                    win.resetPanelDrag();
                                    win.resetMenuDrag();
                                }
                            }
                        }
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: parent.height - height - Theme.s1 - 2
                            width: 32; height: 3; radius: height / 2
                            color: panelGrabArea.dragging || panelGrabArea.containsMouse ? Theme.edge(4) : Theme.edge(1)
                            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                        }
                    }
                }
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
