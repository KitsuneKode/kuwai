// What the lock screen shows (after the reference): the status loose in the
// top-right corner (LockCorner: Bluetooth when on, Wi-Fi or a cable, the
// charge), the island only for a moment (LockIsland: locking, unlocking, a
// timer), the date over a big rounded clock in the theme's tint, a line of
// glanceable things (weather, focus), the next event today (LockEvent), what's
// playing, the notifications that matter (LockNotifs), all on a plate, and "Press any key to unlock" at
// the bottom. A key or a click turns that line into the password
// pill (it rises out of the hint on a spring) and the clock shrinks a little
// to make room; left empty for 12 s it settles back. The wallpaper is
// blurred once and holds still (it drifted all night: a redraw every frame,
// ~120 MB/h of the NVIDIA per-frame leak while locked). Nobody there for
// 30 s and nothing moves: the music's bars rest, the clock wakes once a
// minute; a key, a click or the pointer brings them back. A wrong password shakes the pill
// (PasswordPill) and keeps the keyboard; the right one clears the blur and
// lifts everything off the wallpaper before the lock goes.
//
// `lock` carries the state (Lock.qml); `preview` draws it without a session
// lock, for the off-screen test.
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services
import "../../services/lockPlate.mjs" as Plate
import "../../services/screenWalls.mjs" as Walls
import "clockPalette.mjs" as ClockPalette
import "greeterLook.mjs" as Look
import "lockSharp.mjs" as Sharp
import "lockCues.mjs" as Cues
import "lockKeys.mjs" as LockKeys

Item {
    id: view
    required property var lock
    property bool preview: false
    property string previewWall: ""
    property string screenName: ""
    property bool resting: !preview && Idle.lockResting
    readonly property bool screenHidden: !preview && Saver.screensOff
    readonly property bool dark: screenHidden || !preview && Idle.darkAsked
    readonly property bool obscured: screenHidden || rest.covering
    readonly property bool sharpReady: !!(sharpLoader.item && sharpLoader.item.ready)
    readonly property bool sharpSettled: !!(sharpLoader.item && sharpLoader.item.settled)
    readonly property bool unlockNear: Sharp.unlockNear({ entered: entered, asking: asking, challenge: !!view.lock.challenge, checking: !!view.lock.checking, leaving: !!view.lock.leaving, finger: !!view.lock.fingerReady })
    readonly property bool needSharp: !obscured && (u > 0 || !preview && unlockNear)

    readonly property string home: Quickshell.env("HOME")
    readonly property date now: clockFace.now
    // Someone's there: for 30 s after the last key, click or pointer move.
    // Without them the lock draws nothing new (LockMedia rests its bars).
    property bool awake: true
    onObscuredChanged: if (obscured) awake = false
    function stir() { if (obscured) return; awake = true; idleFor.restart(); }
    Timer { id: idleFor; interval: 30000; running: !view.obscured && view.awake; onTriggered: view.awake = false }
    // The clock's tint: the theme's accent, lifted towards white. That alone does
    // not make it readable over a light wallpaper: ClockGround below does.
    readonly property color tint: Theme.lockTint(Theme.accent)
    readonly property var clockPick: ClockPalette.clockInk({ mode: Settings.lockClockColor, accent: Theme.accent, mood: ground.mood, bright: ground.bright, dim: ground.dim, base: ground.base, most: ground.most })
    readonly property color clockInk: Qt.rgba(clockPick.r, clockPick.g, clockPick.b, 1)

    // Asking for the password, or just showing the time.
    property bool asking: false
    property var tapped: null
    onAskingChanged: if (!asking) dropTap()
    function dropTap() {
        if (tapped && view.lock.openAfter === tapped && !view.lock.leaving) view.lock.openAfter = null;
        tapped = null;
    }
    function tap(item) { tapped = item; view.lock.openAfter = item; ask(); }
    function ask() { Idle.restTouched(); asking = true; settle.restart(); entry.focusField(); stir(); }
    Timer { id: settle; interval: 12000; onTriggered: if (view.lock.password === "" && !view.lock.checking && view.lock.error === "") view.asking = false }
    Connections {
        target: view.lock
        function onPasswordChanged() { view.stir(); if (view.lock.password !== "") { view.asking = true; settle.restart(); } }
        function onErrorChanged() { if (view.lock.error !== "") view.asking = true; }
    }

    // Unlocking: the blur clears and the wallpaper settles to the desktop's
    // own size while everything on it lifts away; then the lock goes, onto
    // that same wallpaper (Lock.qml waits for this).
    readonly property real move: Theme.reduceMotion ? 0 : 1
    property real u: preview ? 0 : 1
    property bool entered: preview
    property bool enterQueued: false
    onSharpSettledChanged: if (sharpSettled && enterQueued) enter()
    function enter() {
        if (entered || view.lock.leaving) return;
        if (!preview && needSharp && !sharpSettled && enterWait.running) { enterQueued = true; return; }
        enterQueued = false;
        entered = true;
        enterWait.stop();
        enterAnim.restart();
        if (!preview) focusGrab.arm();
    }
    property bool wakeArmed: false
    property int wakeKey: 0
    property alias powerNear: power.near
    onDarkChanged: {
        if (dark) { wakeArmed = true; wakeLate.stop(); entry.focusField(); }
        else wakeLate.restart();
    }
    Timer { id: wakeLate; interval: Theme.hoverLeaveMs; onTriggered: view.wakeArmed = false }
    readonly property bool farewell: !preview && Goodbye.onLock && Goodbye.kind !== ""
    readonly property Item focusedItem: Window.activeFocusItem
    onFocusedItemChanged: if (!preview) Qt.callLater(entry.reclaim)
    function report() {
        const f = focusedItem;
        return { screen: screenName, focus: entry.fieldFocused ? "password" : f ? f.Accessible.name : "", asking: asking, dark: dark, menu: power.open, shown: power.shown, notice: PowerActions.notice, boxes: power.boxes() };
    }
    function requestPower(id) { power.show(); power.choose(id); }
    function step(forward) {
        power.close(true);
        const to = entry.inputField.nextItemInFocusChain(forward);
        if (to) to.forceActiveFocus(forward ? Qt.TabFocusReason : Qt.BacktabFocusReason);
    }
    function typed(e) {
        if (!entry.routeKey(e)) return false;
        power.close(false);
        return true;
    }
    function key(e) {
        const woke = LockKeys.waking({ armed: wakeArmed, key: wakeKey }, e.key, e.isAutoRepeat);
        wakeArmed = woke.armed;
        wakeKey = woke.key;
        if (woke.eaten) { Idle.lighten(); return true; }
        if (farewell) return true;
        stir();
        if (!entry.fieldFocused) return typed(e);
        const to = LockKeys.fromField(e, { empty: view.lock.password === "", open: power.open, cards: notifs.count });
        if (to === "next" || to === "previous") step(to === "next");
        else if (to === "close") power.close(false);
        else if (to === "menu-first" || to === "menu-last") power.enter(to === "menu-first" ? 0 : -1);
        else if (to === "cards-first" || to === "cards-last") notifs.focusAt(to === "cards-first" ? 0 : -1);
        else {
            if (to === "type") power.close(false);
            return false;
        }
        return true;
    }
    FocusGrabber { id: focusGrab; target: view.preview ? null : entry.inputField }
    Connections { target: view.lock; ignoreUnknownSignals: true; function onSecureChanged() { if (view.lock.secure) view.enter(); } }
    Timer { id: enterWait; interval: Theme.lockClaimMs / 4; running: !view.preview; onTriggered: view.enter() }
    Component.onCompleted: {
        if (view.lock.password !== "") { asking = true; settle.restart(); }
        if (!preview && view.lock.secure === true) Qt.callLater(view.enter);
    }
    NumberAnimation {
        id: enterAnim
        target: view; property: "u"; to: 0
        duration: Theme.reduceMotion ? Theme.enterMs : Theme.lockEnterMs
        easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut
    }
    SequentialAnimation {
        id: unlockAnim
        PauseAnimation { duration: Theme.reduceMotion ? 0 : Theme.unlockLeadMs }
        NumberAnimation {
            target: view; property: "u"; to: 1; duration: Theme.unlockMs
            easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeDrawer
        }
    }
    Connections { target: view.lock; function onLeavingChanged() { if (view.lock.leaving) { enterAnim.stop(); view.entered = true; unlockAnim.restart(); } else if (view.lock.locked) { unlockAnim.stop(); enterAnim.restart(); } } }

    readonly property string desktopWall: Hyde.wallpaperFor(view.screenName)
    readonly property string globalWall: Hyde.wallpaperFile || Hyde.wallpaper
    readonly property var lockWalls: Walls.wallChain(view.preview && view.previewWall !== "" ? view.previewWall : Hyde.lockWallpaperFile, view.desktopWall, view.globalWall)
    readonly property var desktopWalls: Walls.wallChain(view.desktopWall, view.globalWall)
    property int lockTry: 0
    property int desktopTry: 0
    readonly property string lockKey: lockWalls.join("\n")
    readonly property string desktopKey: desktopWalls.join("\n")
    onLockKeyChanged: lockTry = 0
    onDesktopKeyChanged: desktopTry = 0
    readonly property string lockWall: lockTry < lockWalls.length ? lockWalls[lockTry] : ""
    readonly property string lockSource: Walls.fileUrl(lockWall)
    readonly property string desktopSource: Walls.fileUrl(desktopWalls[desktopTry] || "")
    function failed(img, which) {
        if (img.status !== Image.Error) return;
        if (which === "lock" && lockTry < lockWalls.length) lockTry++;
        else if (which === "desktop" && desktopTry < desktopWalls.length) desktopTry++;
    }
    function coverCrop(img) {
        const c = Look.coverCrop(img.implicitWidth, img.implicitHeight, width, height);
        return Qt.vector4d(c.x, c.y, c.z, c.w);
    }

    // ── Background ───────────────────────────────────────────────────────
    Item {
        anchors.fill: parent
        visible: !view.obscured
        scale: 1 + 0.08 * (1 - view.u) * view.move
        // The wallpaper, decoded small and blurred once: the layer caches the
        // result.
        Image {
            id: wall
            width: Math.ceil(parent.width / 2)
            height: Math.ceil(parent.height / 2)
            source: view.lockSource      // none: the desktop's ground below (Theme.desktop)
            sourceSize: Qt.size(640, 360)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            visible: false
            onStatusChanged: view.failed(wall, "lock")
        }
        Loader {
            id: wallBlur
            anchors.fill: parent
            active: !view.obscured && wall.status === Image.Ready
            sourceComponent: Item {
                anchors.fill: parent
                opacity: view.sharpReady ? 1 : 1 - view.u
                Item {
                    width: Math.ceil(parent.width / 2)
                    height: Math.ceil(parent.height / 2)
                    scale: 2
                    transformOrigin: Item.TopLeft
                    layer.enabled: true
                    layer.smooth: true
                    MultiEffect { anchors.fill: parent; source: wall; blurEnabled: true; blur: 1; blurMax: 24; saturation: 0.55 }
                }
            }
        }
        // While music plays, its cover over the wallpaper: blurred a long way
        // and darkened, so it's the room's colour, not a picture to read. One
        // still layer (blurred once, cached); it only redraws while it fades,
        // when the track changes. It goes with the blur on unlock.
        Image {
            id: lockArt
            width: Math.ceil(parent.width / 2)
            height: Math.ceil(parent.height / 2)
            source: !view.obscured && Media.playing ? Media.safeArt : ""
            sourceSize: Qt.size(256, 256)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            visible: false
        }
        Item {
            id: artWrap
            anchors.fill: parent
            property real artFade: view.artShown ? 1 : 0
            Behavior on artFade { enabled: !view.obscured; NumberAnimation { duration: Theme.artMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut } }
            opacity: artFade * (1 - view.u)
            visible: !view.obscured && opacity > 0.01
            Loader {
                anchors.fill: parent
                active: artWrap.visible && lockArt.status === Image.Ready
                sourceComponent: Item {
                    width: Math.ceil(parent.width / 2)
                    height: Math.ceil(parent.height / 2)
                    scale: 2
                    transformOrigin: Item.TopLeft
                    layer.enabled: true
                    layer.smooth: true
                    MultiEffect { anchors.fill: parent; source: lockArt; blurEnabled: true; blur: 1; blurMax: 32; saturation: 0.55; brightness: -0.18 }
                }
            }
        }
        // The same picture sharp: the lock closes out of it, and opens back onto it.
        Loader {
            id: sharpLoader
            anchors.fill: parent
            active: view.needSharp
            sourceComponent: Item {
                readonly property bool ready: sharp.status === Image.Ready
                readonly property bool settled: sharp.status !== Image.Loading
                Image {
                    id: sharp
                    anchors.fill: parent
                    visible: false
                    source: !view.preview || view.u > 0 ? view.desktopSource : ""
                    sourceSize: Qt.size(Math.round(view.width * Theme.pixelRatio(this)), Math.round(view.height * Theme.pixelRatio(this)))
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: false
                    onStatusChanged: view.failed(sharp, "desktop")
                }
                ShaderEffect {
                    anchors.fill: parent
                    visible: view.u > 0 && sharp.status === Image.Ready
                    property var source: sharp
                    property color accent: view.tint
                    property vector2d size: Qt.vector2d(width, height)
                    property vector2d center: Qt.vector2d(width / 2, height / 2)
                    property real mode: Theme.reduceMotion ? 2 : 1
                    property real t: view.u
                    property real radius: 0
                    property real invert: 0
                    property vector4d crop: view.coverCrop(sharp)
                    fragmentShader: Qt.resolvedUrl("../../shaders/portal.frag.qsb")
                }
            }
        }
    }
    Rectangle { anchors.fill: parent; visible: !view.obscured; color: Qt.rgba(0, 0, 0, 0.22 * (1 - view.u)) }
    // Under the date and clock, as much darker as this wallpaper needs (none
    // over a dark one). It goes with the scrim on unlock.
    ClockGround { id: ground; anchors.fill: parent; visible: !view.obscured; active: !view.obscured; source: view.artShown ? lockArt.source : wall.source; ink: view.clockInk; want: ClockPalette.TARGET; base: 0.22; face: clockFace; opacity: 1 - view.u }
    readonly property bool artShown: !view.obscured && Media.playing && lockArt.status === Image.Ready
    WallTone {
        id: tones
        active: !view.obscured
        externalPixels: true
        pixels: ground.sampledPixels
        source: view.artShown ? lockArt.source : wall.source
        zones: [
            Plate.zoneOf(cards, view.width, view.height),
            Plate.zoneOf({ x: unlockBox.x + hint.x, y: unlockBox.y + hint.y, width: hint.width, height: hint.height }, view.width, view.height)
        ]
    }
    property real plate: Plate.plateFor(tones.tones[0] || 0, {
        scrim: 0.22, frost: Theme.platter.a, tone: Theme.glassBlack.r, most: Theme.glassIsland.a,
        inks: [{ alpha: 1, want: 4.5 }, { alpha: 0.5, want: 3 }]
    })
    property real hintPlate: Plate.plateFor(tones.tones[1] || 0, {
        scrim: 0.22, frost: 0, tone: Theme.glassBlack.r, most: Theme.glassIsland.a,
        inks: [{ alpha: 0.85 * view.tint.a, tone: Plate.grey(Theme.luminance(view.tint)), want: 4.5 }]
    })
    Behavior on plate { enabled: !view.obscured; NumberAnimation { duration: Theme.artMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut } }
    Behavior on hintPlate { enabled: !view.obscured; NumberAnimation { duration: Theme.artMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut } }

    // ── What sits on the wallpaper (lifts away on unlock) ────────────────
    Item {
        id: content
        anchors.fill: parent
        opacity: 1 - view.u
        visible: !view.obscured
        transform: Translate { y: -view.u * 40 * view.move }
        scale: 1 + view.u * 0.03 * view.move

        // ── Status in the corner, a timer in the island ──────────────────────
        LockCorner {
            id: corner
            shown: 1 - view.u
        }

        // ── Date, time, glance ───────────────────────────────────────────────
        // Asking for the password, it makes room: smaller, a little higher.
        ClockFace {
            id: clockFace
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.round(parent.height * Theme.lockClockTop) - ask.value * 24 * view.move
            transformOrigin: Item.Top
            scale: 1 - ask.value * 0.16 * view.move
            running: !view.obscured
            ink: view.clockInk
            screenH: view.height
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: SystemStats.weatherTemp !== "" || Notifs.muted || AgentDesktops.count > 0
                spacing: Theme.s5
                ClockChip { visible: SystemStats.weatherTemp !== ""; glyph: SystemStats.weatherGlyph; text: SystemStats.weatherTemp; size: clockFace.lineSize; color: view.clockInk }
                ClockChip { visible: Notifs.muted; glyph: "\u{f0594}"; text: "Do Not Disturb"; size: clockFace.lineSize; color: view.clockInk }
                ClockChip { visible: AgentDesktops.count > 0; icon: "monitor-play"; text: AgentDesktops.countText; size: clockFace.lineSize; color: view.clockInk }
            }
        }

        // ── Now playing ──────────────────────────────────────────────────────
        Column {
            id: cards
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.max(Math.round(parent.height * 0.46), Math.round(parent.height * Theme.lockClockTop) + clockFace.height + Theme.s3)
            spacing: 12
            LockEvent { id: nextEvent; anchors.horizontalCenter: parent.horizontalCenter; now: view.now.getTime(); plate: view.plate }
            LockMedia { id: media; anchors.horizontalCenter: parent.horizontalCenter; plate: view.plate; live: !view.obscured && (view.awake || view.preview); onEnded: entry.focusField() }
            LockNotifs {
                id: notifs
                anchors.horizontalCenter: parent.horizontalCenter
                plate: view.plate
                room: unlockBox.y + Math.min(hint.y, entry.y) - cards.y - (media.visible ? media.height + cards.spacing : 0) - (nextEvent.visible ? nextEvent.height + cards.spacing : 0) - Theme.s4
                onTapped: item => view.tap(item)
                onEnded: entry.focusField()
            }
        }

        LockPower {
            id: power
            anchors { right: parent.right; bottom: parent.bottom }
            z: 1
            host: view
            awake: view.awake || view.preview
            away: view.obscured || view.dark || !!view.lock.leaving
            onTyped: e => { if (view.typed(e)) e.accepted = true; }
        }

        // ── Unlock ───────────────────────────────────────────────────────────
        Spring { id: ask; tier: Theme.surfaceIn; target: view.asking || view.lock.checking || view.lock.error !== "" ? 1 : 0 }
        Item {
            id: unlockBox
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Math.round(parent.height * 0.08)
            width: Theme.sp(Theme.lockPillW); height: Math.max(Theme.sp(76), entry.implicitHeight)

            Rectangle {
                anchors.centerIn: hint
                width: hint.width + Theme.s5; height: hint.height + Theme.s3
                radius: height / 2
                opacity: hint.opacity
                visible: hint.visible && view.hintPlate > 0.005
                color: Qt.alpha(Theme.glassBlack, view.hintPlate)
            }
            Label {
                id: hint
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                opacity: Math.max(0, 1 - ask.value * 2)
                visible: opacity > 0.01
                text: Cues.hintLine({ finger: !!view.lock.fingerReady, fingerSaid: view.lock.fingerSaid || "" })
                size: Theme.tLockBody; weight: Theme.wMedium
                color: Qt.alpha(view.tint, Theme.lockHintAlpha)
            }

            PasswordPill {
                id: entry
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                opacity: Math.max(0, Math.min(1, (ask.value - 0.3) / 0.6))
                transform: Translate { y: (1 - Math.min(1, ask.value)) * 14 }
                lock: view.lock
                preview: view.preview
                asking: view.asking
                keysFirst: view.preview ? null : view
                placeholder: view.lock.challenge ? view.lock.challenge : view.lock.openAfter ? "Unlock to open " + (view.lock.openAfter.app || "it") : "Enter password"
                onActivity: view.ask()
                onDismissed: { view.dropTap(); view.asking = false; }
            }
            Avatar {
                x: entry.x + (entry.width - entry.pillWidth) / 2 - width - Theme.s2
                y: entry.y
                width: entry.pillHeight; height: width
                opacity: entry.opacity
                transform: Translate { y: (1 - Math.min(1, ask.value)) * 14 }
                visible: opacity > 0.01
                path: view.lock.face || ""
                stamp: view.lock.faceStamp || 0
                name: view.lock.name || ""
                user: view.lock.name || ""
                tint: view.tint
                textSize: Theme.tCallout
            }
        }
    }

    LockRest { id: rest; anchors.fill: parent; wallpaper: view.lockWall; resting: view.resting && !view.lock.leaving && !Alarms.ringing && !lockIsland.lifts; instant: view.preview }

    // Above what lifts away and the rest: it says "Unlocked" until the lock goes.
    LockIsland { id: lockIsland; lock: view.lock; preview: view.preview; entered: view.entered; resting: view.resting; screenName: view.screenName }

    // Any click wakes the password pill too.
    TapHandler {
        onTapped: p => {
            if (power.covers(view, p.position)) return;
            if (power.open) power.close(true);
            else view.ask();
        }
    }
    // Keys a control Tab reached doesn't use: Esc or typing goes back to the field.
    Keys.onPressed: e => { Idle.restTouched(); if (view.key(e)) e.accepted = true; }
    Accessible.role: Accessible.Pane
    Accessible.name: "Locked"
    Accessible.onPressAction: view.ask()
    // The pointer moving counts as someone there (it doesn't open the pill).
    HoverHandler { onPointChanged: view.stir() }

    // Volume and brightness keys: their HUD (the session's own is under the lock).
    LockOsd {
        active: !view.preview
        lock: view.lock
        screenName: view.screenName
        brightnessFeed: true
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 72 }
        z: 50
    }

    readonly property Item surfaceScrim: lockScrim
    SurfaceScrim { id: lockScrim; cornerRadius: 0 }
    Rectangle { anchors.fill: parent; z: 2000; visible: !view.preview && Idle.darkAsked; color: "black" }
    Loader {
        anchors.fill: parent
        z: 2000
        id: bye
        property bool fading: false
        active: view.farewell || fading
        onLoaded: fading = true
        sourceComponent: Farewell { kind: view.farewell ? Goodbye.kind : ""; onDone: Goodbye.black(); onVisibleChanged: if (!visible) bye.fading = false }
    }
}
