// What the login screen shows (greeter.qml): the lock screen's own clock
// (LockStand) and password block (LockEntry) where the lock has them, so
// logging in and unlocking are one screen. Its own: the picture's breath, the
// power row in the corner, each held to act (HoldButton), then a goodbye
// (Farewell), and your picture opening into your desktop's wallpaper. Left
// empty for 20 s, or on Esc, it settles back.
//
// `lock` carries the state (greeter.qml): password, checking, error,
// failures, leaving, farewell, submit(), name, face, wallpaper, desktopWall,
// accent, power(action), powered().
import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.services
import "../../services/powerActions.mjs" as Actions
import "../../services/lockPlate.mjs" as Plate
import "greeterLook.mjs" as Look
import "clockPalette.mjs" as ClockPalette
import "lockFaces.mjs" as Faces

Item {
    id: view
    required property var lock
    property bool preview: false
    property string screenName: ""

    readonly property color accent: view.lock.accent || Theme.accent
    readonly property color tint: Theme.lockTint(accent)
    readonly property var clockPick: ClockPalette.clockInk({ mode: Settings.lockClockColor, accent: accent, mood: topGround.mood, bright: topGround.bright, dim: topGround.dim, base: topGround.base, most: topGround.most })
    readonly property color clockInk: Qt.rgba(clockPick.r, clockPick.g, clockPick.b, 1)
    readonly property real move: Theme.reduceMotion ? 0 : 1
    readonly property real dimmed: Faces.dimOf(stand.look.dim)
    readonly property real bottomShade: 0.55
    readonly property real bottomReach: 0.45
    readonly property date now: stand.now
    readonly property alias entry: you.field
    property string look: Look.look(view.lock.look)
    readonly property bool caustic: look === "caustic"
    readonly property real restFrost: 0.4
    readonly property real seed: preview ? 3.7 : Math.random() * 40
    function crop(img) {
        const c = Look.coverCrop(img.implicitWidth, img.implicitHeight, width, height);
        return Qt.vector4d(c.x, c.y, c.z, c.w);
    }
    readonly property rect clockBox: Qt.rect(stand.x, stand.y + lift(tClock), stand.width, stand.height)
    readonly property rect pillBox: Qt.rect(you.pillBox.x, you.pillBox.y + lift(tHint), you.pillBox.width, you.pillBox.height)

    property int rippleSlot: 3
    property real age0: 1
    property real age1: 1
    property real age2: 1
    property real age3: 1
    readonly property var ripples: [rippleA, rippleB, rippleC, rippleD]
    function ripple() {
        if (preview || Theme.reduceMotion) return;
        rippleSlot = Look.nextSlot(rippleSlot);
        const anim = ripples[rippleSlot];
        anim.stop();
        view["age" + rippleSlot] = 0;
        anim.start();
    }
    NumberAnimation { id: rippleA; target: view; property: "age0"; to: 1; duration: Theme.greetRippleMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    NumberAnimation { id: rippleB; target: view; property: "age1"; to: 1; duration: Theme.greetRippleMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    NumberAnimation { id: rippleC; target: view; property: "age2"; to: 1; duration: Theme.greetRippleMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    NumberAnimation { id: rippleD; target: view; property: "age3"; to: 1; duration: Theme.greetRippleMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }

    property bool awake: true
    function wake() { awake = true; causticRest.restart(); }
    Timer { id: causticRest; interval: Theme.greetCausticIdleMs; running: view.caustic && view.awake; onTriggered: view.awake = false }

    // ── Rest ⇄ asking ────────────────────────────────────────────────────
    property bool asking: false
    function ask() { asking = true; settle.restart(); entry.focusField(); wake(); }
    Timer { id: settle; interval: 20000; onTriggered: if (view.lock.password === "" && !view.lock.checking && view.lock.error === "") view.asking = false }
    Connections {
        target: view.lock
        function onPasswordChanged() { view.wake(); if (view.lock.password !== "") { view.asking = true; settle.restart(); view.ripple(); } }
        function onErrorChanged() { if (view.lock.error !== "") view.asking = true; }
    }
    // One critically damped spring for every shared move, so the clock and
    // you travel as one gesture; `fp` is where things are (snaps under
    // reduced motion), `f` how visible.
    Spring { id: focusSpring; tier: Theme.surfaceIn; target: view.asking || view.lock.checking || view.lock.error !== "" ? 1 : 0 }
    readonly property real f: Math.max(0, Math.min(1, focusSpring.value))
    readonly property real fp: move ? focusSpring.value : (asking || view.lock.checking || view.lock.error !== "" ? 1 : 0)

    // ── Choreography ─────────────────────────────────────────────────────
    property real tWall: 0
    property real tClock: 0
    property real tHint: 0
    property real tPower: 0
    property real tCorner: 0
    property real leave: 0

    component Step: SequentialAnimation {
        id: step
        property alias target: anim.target
        property alias property: anim.property
        property int delay: 0
        property int duration: Theme.greetStepMs
        PauseAnimation { duration: step.delay }
        NumberAnimation {
            id: anim
            to: 1
            duration: step.duration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.easeOut
        }
    }
    ParallelAnimation {
        id: intro
        Step { target: view; property: "tWall"; duration: Theme.greetWallMs }
        Step { target: view; property: "tClock"; delay: 260; duration: Theme.greetClockMs }
        Step { target: view; property: "tHint"; delay: 520 }
        Step { target: view; property: "tPower"; delay: 600 }
        Step { target: view; property: "tCorner"; delay: 660; duration: Theme.pulseMs }
    }
    NumberAnimation {
        id: outro
        target: view; property: "leave"; to: 1
        duration: Theme.greetOutMs
        easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut
    }
        Component.onCompleted: {
        Announce.attach(view);
        if (preview) { tWall = tClock = tHint = tPower = tCorner = 1; }
        else intro.start();
        if (view.lock.password !== "" || view.lock.error !== "" || view.lock.checking) {
            asking = true;
            if (preview) focusSpring.settle();
        }
        entry.focusField();
        if (!preview) focusGrab.arm();
    }
    FocusGrabber { id: focusGrab; target: view.preview ? null : entry.inputField }
    // A goodbye quiets everything under it.
    function shown(t) { return t * (1 - leave) * (1 - bye.tIn); }
    function lift(t) { return ((1 - t) * 12 - leave * 10) * move; }

    // ── The picture ──────────────────────────────────────────────────────
    // Breath on glass: a light uneven frost at rest, full while asking, kept
    // off the clock and the pill; each key sends a clear ripple from the pill.
    Item {
        id: picture
        anchors.fill: parent
        opacity: view.tWall
        scale: 1 + (0.04 * (1 - view.tWall) + 0.03 * view.fp + 0.05 * view.leave) * view.move
        Image {
            id: wall
            anchors.fill: parent
            visible: !breath.visible
            source: view.lock.wallpaper ? "file://" + view.lock.wallpaper : ""
            sourceSize: Qt.size(Theme.screenSize(Screen, "width", 1920), Theme.screenSize(Screen, "height", 1080))
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }
        Image {
            id: wallSmall
            anchors.fill: parent
            source: wall.source
            sourceSize: Qt.size(640, 360)
            fillMode: Image.PreserveAspectCrop
            mipmap: true
            asynchronous: true
            visible: false
        }
        ShaderEffect {
            id: breath
            anchors.fill: parent
            visible: wall.status === Image.Ready && wallSmall.status === Image.Ready
            property variant sharp: wall
            property variant soft: wallSmall
            property vector2d size: Qt.vector2d(width, height)
            property vector2d pill: Qt.vector2d(view.pillBox.x + view.pillBox.width / 2, view.pillBox.y + view.pillBox.height / 2)
            property vector2d opening: Qt.vector2d(view.revealAt.x, view.revealAt.y)
            property vector4d clockBox: Qt.vector4d(view.clockBox.x, view.clockBox.y, view.clockBox.width, view.clockBox.height)
            property vector4d pillBox: Qt.vector4d(view.pillBox.x, view.pillBox.y, view.pillBox.width, view.pillBox.height)
            property vector4d keyAge: Qt.vector4d(view.age0, view.age1, view.age2, view.age3)
            property vector4d cropSharp: view.crop(wall)
            property vector4d cropSoft: view.crop(wallSmall)
            property real frost: Look.frost(view.restFrost, view.f)
            property real clear: view.tReveal
            property real mode: 0
            property real motion: view.move
            property real seed: view.seed
            fragmentShader: Qt.resolvedUrl("../../shaders/greeter_breath.frag.qsb")
        }
        Item {
            id: veil
            width: Math.ceil(parent.width / 2)
            height: Math.ceil(parent.height / 2)
            scale: 2
            transformOrigin: Item.TopLeft
            visible: view.caustic && breath.visible
            opacity: (1 - 0.6 * view.f) * (1 - view.leave)
            layer.enabled: visible
            layer.smooth: true
            ShaderEffect {
                id: causticInk
                anchors.fill: parent
                property vector2d size: Qt.vector2d(width, height)
                property vector2d notch: Qt.vector2d(width / 2, 0)
                property real time: 7.3
                property real strength: 0.16
                fragmentShader: Qt.resolvedUrl("../../shaders/greeter_caustic.frag.qsb")
            }
            FrameAnimation {
                running: veil.visible && view.awake && !view.preview && !Theme.reduceMotion
                onTriggered: causticInk.time += frameTime
            }
        }
        // Shade where the words sit: the face's own dim, more at the bottom.
        Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, view.dimmed) }
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: parent.height * view.bottomReach
            gradient: Gradient {
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 1; color: Qt.rgba(0, 0, 0, view.bottomShade) }
            }
        }
        ClockGround {
            id: topGround
            anchors.fill: parent
            source: wall.source; ink: view.clockInk; want: Math.max(Theme.lockSmallWant, ClockPalette.TARGET)
            base: view.dimmed
            area: Qt.rect(stand.x, stand.y, stand.width, stand.height)
        }
        ClockGround {
            id: bottomGround
            anchors.fill: parent
            source: wall.source; ink: view.tint; edge: Qt.BottomEdge; want: Theme.lockSmallWant
            area: Qt.rect(you.x, Math.min(you.y, power.y), power.x + power.width - you.x, view.height - Math.min(you.y, power.y))
            base: view.bottomShade * Math.max(0, Math.min(1, (zone.y - (1 - view.bottomReach)) / view.bottomReach))
        }
    }

    LockStand {
        id: stand
        areaW: view.width
        areaH: view.height
        floor: you.ceiling
        x: Math.round(aside ? spot.x : (view.width - width) / 2)
        y: Math.round(spot.y)
        opacity: view.shown(view.tClock)
        ink: view.clockInk
        transform: [
            Scale { origin.x: stand.width / 2; xScale: 1 - view.fp * 0.12 * view.move; yScale: xScale },
            Translate { y: view.lift(view.tClock) - view.fp * 24 * view.move }
        ]
    }

    LockEntry {
        id: you
        readonly property bool crowded: power.x < x + width + Theme.s5
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Math.max(Math.round(view.height * Theme.lockEntryFoot), crowded ? power.height + 2 * Theme.s5 : 0) }
        opacity: view.shown(view.tHint)
        transform: Translate { y: view.lift(view.tHint) }
        lock: view.lock
        preview: view.preview
        asking: view.asking
        ask: view.f
        tint: view.tint
        accent: view.accent
        words: "Press any key to log in"
        placeholder: view.lock.challenge || "Enter password"
        onActivity: view.ask()
        onDismissed: view.asking = false
    }

    Row {
        id: power
        anchors { right: parent.right; bottom: parent.bottom; rightMargin: 26; bottomMargin: Theme.s5 }
        spacing: Theme.s5
        opacity: view.shown(view.tPower) * (Theme.contrast ? 1 : 0.75 + 0.25 * view.f)
        transform: Translate { y: view.lift(view.tPower) }
        HoldButton { id: sleepBtn; glyph: Actions.ACTIONS.sleep.glyph; label: Actions.ACTIONS.sleep.label; verb: Actions.ACTIONS.sleep.verb; accent: view.accent; onFired: view.lock.power("suspend"); onConfirmRequested: view.confirmPower(sleepBtn, "suspend") }
        HoldButton { id: restartBtn; glyph: Actions.ACTIONS.reboot.glyph; label: Actions.ACTIONS.reboot.label; verb: Actions.ACTIONS.reboot.verb; accent: view.accent; onFired: view.lock.power("reboot"); onConfirmRequested: view.confirmPower(restartBtn, "reboot") }
        HoldButton { id: shutBtn; glyph: Actions.ACTIONS.poweroff.glyph; label: Actions.ACTIONS.poweroff.label; verb: Actions.ACTIONS.poweroff.verb; accent: view.accent; onFired: view.lock.power("poweroff"); onConfirmRequested: view.confirmPower(shutBtn, "poweroff") }
    }

    readonly property Item surfaceScrim: loginScrim
    SurfaceScrim { id: loginScrim; cornerRadius: 0 }
    property string pendingPower: ""
    function requestPower(action) {
        if (action === "suspend") confirmPower(sleepBtn, action);
        if (action === "reboot") confirmPower(restartBtn, action);
        if (action === "poweroff") confirmPower(shutBtn, action);
    }
    function confirmPower(button, action) {
        if (view.lock.leaving || view.lock.farewell) return;
        view.pendingPower = action;
        powerConfirm.title = button.label + " now?";
        powerConfirm.confirmLabel = button.label;
        powerConfirm.returnFocus = button;
        powerConfirm.open();
    }
    ConfirmationDialog {
        id: powerConfirm
        destructive: view.pendingPower !== "suspend"
        parent: view
        onConfirmed: { const a = view.pendingPower; view.pendingPower = ""; if (a !== "" && !view.lock.leaving && !view.lock.farewell) view.lock.power(a); }
        onRejected: view.pendingPower = ""
    }

    LockCorner { id: corner; wallTone: cornerTone.tones[0] || 0; scrim: 1 - (1 - view.dimmed) * (1 - topGround.shade); shown: view.shown(view.tCorner) }
    WallTone {
        id: cornerTone
        externalPixels: true
        grid: topGround.sampledGrid
        pixels: topGround.sampledPixels
        source: wall.source
        zones: [Plate.zoneOf(corner, view.width, view.height)]
    }

    // A click anywhere asks (and puts the keyboard back in the field).
    TapHandler { onTapped: p => { if (!powerConfirm.visible && !power.contains(power.mapFromItem(view, p.position))) view.ask(); } }
    // Keys a control Tab reached doesn't use: Esc or typing goes back to the field.
    Keys.onPressed: e => { view.wake(); if (entry.routeKey(e)) e.accepted = true; }
    Accessible.role: Accessible.Pane
    Component.onDestruction: Announce.detach(view)
    Accessible.name: "Log in as " + view.lock.name
    Accessible.onPressAction: view.ask()

    // ── Logging in: your picture opens into your desktop ─────────────────
    property real tReveal: 0
    property point revealAt: Qt.point(width / 2, height / 2)
    SequentialAnimation {
        id: reveal
        NumberAnimation {
            target: view; property: "tReveal"; to: 1
            duration: Theme.loginRevealMs
            easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeDrawer
        }
    }
    Connections {
        target: view.lock
        function onLeavingChanged() {
            if (!view.lock.leaving) {
                outro.stop();
                reveal.stop();
                view.leave = 0;
                view.tReveal = 0;
                view.ask();
                return;
            }
            view.revealAt = you.picture.mapToItem(view, you.picture.width / 2, you.picture.height / 2);
            outro.start();
            if (desk.status === Image.Ready || !view.lock.desktopWall) reveal.start();
        }
    }
    Rectangle { anchors.fill: parent; color: Theme.desktop; opacity: desk.status === Image.Ready ? 0 : view.leave }   // no wallpaper: the desktop as it is
    Image {
        id: desk
        anchors.fill: parent
        visible: false
        source: view.lock.desktopWall ? "file://" + view.lock.desktopWall : ""
        sourceSize: Qt.size(Theme.screenSize(Screen, "width", 1920), Theme.screenSize(Screen, "height", 1080))
        fillMode: Image.PreserveAspectCrop
        mipmap: true
        asynchronous: true
        onStatusChanged: if (status === Image.Ready && view.lock.leaving && !reveal.running && view.tReveal === 0) reveal.start()
    }
    ShaderEffect {
        id: evaporate
        anchors.fill: parent
        visible: view.tReveal > 0 && desk.status === Image.Ready
        property variant sharp: desk
        property variant soft: desk
        property vector2d size: Qt.vector2d(width, height)
        property vector2d pill: Qt.vector2d(view.revealAt.x, view.revealAt.y)
        property vector2d opening: Qt.vector2d(view.revealAt.x, view.revealAt.y)
        property vector4d clockBox: Qt.vector4d(0, 0, 0, 0)
        property vector4d pillBox: Qt.vector4d(0, 0, 0, 0)
        property vector4d keyAge: Qt.vector4d(1, 1, 1, 1)
        property vector4d cropSharp: view.crop(desk)
        property vector4d cropSoft: view.crop(desk)
        property real frost: 0
        property real clear: view.tReveal
        property real mode: 1
        property real motion: view.move
        property real seed: view.seed
        fragmentShader: Qt.resolvedUrl("../../shaders/greeter_breath.frag.qsb")
    }
    Avatar {
        x: view.revealAt.x - width / 2; y: view.revealAt.y - height / 2
        width: you.picture.width; height: width
        visible: view.tReveal > 0
        opacity: 1 - Math.min(1, view.tReveal * 4)
        path: you.picture.path
        name: view.lock.name
        user: view.lock.name
        tint: view.tint
    }
    // The welcome, over your wallpaper as it opens.
    LoginWelcome {
        anchors.centerIn: parent
        name: view.lock.name
        progress: view.tReveal
        motion: view.move
    }

    // ── Goodbye ──────────────────────────────────────────────────────────
    Farewell {
        id: bye
        anchors.fill: parent
        kind: view.lock.farewell || ""
        name: view.lock.name
        onDone: view.lock.powered()
    }

    // Volume and brightness keys: their HUD (the session's own is under the lock).
    LockOsd {
        active: !view.preview && !view.lock.leaving
        screenName: view.screenName
        ddcFile: (Quickshell.env("KUWAI_GREETER_RUN") || Paths.runtime + "/kuwai-greeter") + "/brightness"
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 72 }
        z: 50
    }
}
