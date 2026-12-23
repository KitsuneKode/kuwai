// What the login screen shows (greeter.qml). Everything on one axis, as the
// Mac's login has it: the date, the big clock and a greeting at the top
// centre (where the lock screen puts its clock), you at the bottom centre
// (your picture, your name, "Press any key to log in"), and under you a
// quiet row of sleep / restart / shut down, each held to act (HoldButton),
// then a goodbye (Farewell). The status sits in the top-right corner
// (LockCorner). The picture is sharp at rest: it's art. The first key or
// click focuses it, in place: the picture blurs and dims, the clock steps
// back, your picture grows and the password pill takes the hint's place.
// Left empty for 20 s, or on Esc, it settles back.
//
// Motion: once per boot the picture comes up out of black and the rest
// rises in a short stagger. Logging in, your picture opens into your
// desktop's wallpaper with a welcome over it, which is where the session
// starts. A wrong password shakes the pill and flashes the ring around your
// picture red. Reduced motion keeps only the fades.
//
// `lock` carries the state (greeter.qml): password, checking, error,
// failures, leaving, farewell, submit(), name, face, wallpaper, desktopWall,
// accent, power(action), powered().
import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.components
import "../../services/powerActions.mjs" as Actions
import "greeterLook.mjs" as Look
import "clockPalette.mjs" as ClockPalette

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
    readonly property real topShade: 0.42
    readonly property real topReach: 0.42
    readonly property real bottomShade: 0.55
    readonly property real bottomReach: 0.45
    readonly property date now: clockFace.now
    readonly property int hour: now.getHours()
    readonly property string greeting: hour < 5 ? "Up late" : hour < 12 ? "Good morning" : hour < 17 ? "Good afternoon" : "Good evening"
    property string look: Look.look(view.lock.look)
    readonly property bool caustic: look === "caustic"
    readonly property real restFrost: 0.4
    readonly property real seed: preview ? 3.7 : Math.random() * 40
    function crop(img) {
        const c = Look.coverCrop(img.implicitWidth, img.implicitHeight, width, height);
        return Qt.vector4d(c.x, c.y, c.z, c.w);
    }
    readonly property rect clockBox: Qt.rect(clockFace.x, clockFace.y + lift(tClock), clockFace.width, clockFace.height)
    readonly property rect pillBox: Qt.rect((width - entry.pillWidth) / 2, you.y + pillSlot.y + lift(tHint), entry.pillWidth, entry.pillHeight)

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
    Spring { id: focusSpring; tier: Theme.springSlow; target: view.asking || view.lock.checking || view.lock.error !== "" ? 1 : 0 }
    readonly property real f: Math.max(0, Math.min(1, focusSpring.value))
    readonly property real fp: move ? focusSpring.value : (asking || view.lock.checking || view.lock.error !== "" ? 1 : 0)
    function mix(a, b, t) { return a + (b - a) * t; }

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
        // Shade where the words sit: the clock at the top, you at the
        // bottom; all of it, a touch, when asking.
        Rectangle {
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: parent.height * view.topReach
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(0, 0, 0, view.topShade) }
                GradientStop { position: 1; color: "transparent" }
            }
        }
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: parent.height * view.bottomReach
            gradient: Gradient {
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 1; color: Qt.rgba(0, 0, 0, view.bottomShade) }
            }
        }
        Rectangle { anchors.fill: parent; color: Qt.rgba(0.03, 0.02, 0.03, 0.38 * view.f) }
        ClockGround {
            id: topGround
            anchors.fill: parent
            source: wall.source; ink: view.clockInk; face: clockFace; want: Math.max(Theme.lockSmallWant, ClockPalette.TARGET)
            base: view.topShade * Math.max(0, 1 - (zone.y + zone.height) / view.topReach)
        }
        ClockGround {
            id: bottomGround
            anchors.fill: parent
            source: wall.source; ink: view.tint; edge: Qt.BottomEdge; want: Theme.lockSmallWant
            area: Qt.rect(Math.min(you.x, power.x), you.y, Math.max(you.x + you.width, power.x + power.width) - Math.min(you.x, power.x), view.height - you.y)
            base: view.bottomShade * Math.max(0, Math.min(1, (zone.y - (1 - view.bottomReach)) / view.bottomReach))
        }
    }

    // ── The clock, top centre (where the lock screen has it) ─────────────
    // Asking, it only steps back a little: nothing travels across the screen.
    ClockFace {
        id: clockFace
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(view.height * Theme.lockClockTop)
        transformOrigin: Item.Top
        scale: view.mix(1, 0.9, view.fp)
        opacity: view.shown(view.tClock) * view.mix(1, 0.85, view.f)
        transform: Translate { y: view.lift(view.tClock) }
        ink: view.clockInk
        screenH: view.height
        longDate: true
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: view.greeting
            size: Theme.tLockBody; weight: Theme.wMedium
            color: Qt.alpha(view.clockInk, Theme.lockHintAlpha)
            opacity: 1 - view.f
        }
    }

    // ── You, bottom centre: always there; asking, the pill takes the hint's place
    Column {
        id: you
        anchors { horizontalCenter: parent.horizontalCenter; bottom: power.top; bottomMargin: Math.round(view.height * 0.05) }
        spacing: 0
        opacity: view.shown(view.tHint)
        transform: Translate { y: view.lift(view.tHint) }

        Item {
            id: avatar
            anchors.horizontalCenter: parent.horizontalCenter
            width: 96; height: 96
            transformOrigin: Item.Bottom
            scale: view.mix(0.72, 1, view.fp)
            // The ring: the accent while greetd checks, breathing; a wrong
            // password flashes it red once.
            property real miss: 0
            SequentialAnimation {
                id: missFlash
                NumberAnimation { target: avatar; property: "miss"; to: 1; duration: Theme.kickMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                NumberAnimation { target: avatar; property: "miss"; to: 0; duration: Theme.flashFadeMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
            }
            Connections { target: view.lock; function onFailuresChanged() { missFlash.restart(); } }
            Rectangle {
                id: authRing
                anchors.centerIn: parent
                width: parent.width + avatar.miss * 8 * view.move; height: width
                radius: width / 2
                color: "transparent"
                border.width: 2 + avatar.miss
                border.color: Qt.tint(view.lock.checking ? view.accent : Theme.edge(3), Qt.alpha(Theme.red, avatar.miss))
                Behavior on border.color { enabled: avatar.miss === 0; ColorAnimation { duration: Theme.colorMs } }
                SequentialAnimation on opacity {
                    running: view.lock.checking && !Theme.reduceMotion
                    loops: Animation.Infinite
                    onRunningChanged: if (!running) authRing.opacity = 1
                    NumberAnimation { to: 0.35; duration: Theme.pulseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
                    NumberAnimation { to: 1; duration: Theme.pulseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
                }
            }
            ClippingRectangle {
                anchors.centerIn: parent
                width: 88; height: 88; radius: width / 2
                color: Qt.alpha(view.accent, 0.5)
                Label {
                    anchors.centerIn: parent
                    visible: face.status !== Image.Ready
                    text: view.lock.name.charAt(0).toUpperCase()
                    size: Theme.tLockInitial; weight: Theme.wSemibold
                    color: "white"
                }
                Image {
                    id: face
                    anchors.fill: parent
                    source: view.lock.face ? "file://" + view.lock.face : ""
                    sourceSize: Qt.size(176, 176)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                }
            }
        }
        Item { width: 1; height: 12 }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: view.lock.name
            size: Theme.tLockName; weight: Theme.wSemibold
            color: "white"
        }
        Item { width: 1; height: 16 }
        Item {
            id: pillSlot
            anchors.horizontalCenter: parent.horizontalCenter
            // Room for the pill and its line (Caps Lock, a wrong password)
            // underneath, so either showing moves nothing.
            width: Theme.sp(Theme.lockPillW); height: Math.max(Theme.sp(76), entry.implicitHeight)
            Label {
                anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: Math.round((entry.pillHeight - height) / 2) }
                opacity: Math.max(0, 1 - view.f * 2.5)
                visible: opacity > 0.01
                text: "Press any key to log in"
                size: Theme.tLockBody; weight: Theme.wMedium
                color: Qt.alpha(view.tint, Theme.lockHintAlpha)
            }
            PasswordPill {
                id: entry
                anchors { horizontalCenter: parent.horizontalCenter; top: parent.top }
                opacity: view.f
                scale: 0.96 + 0.04 * Math.min(1, view.fp)
                lock: view.lock
                preview: view.preview
                asking: view.asking
                accent: view.accent
                onActivity: view.ask()
                onDismissed: view.asking = false
            }
        }
    }

    // ── Sleep, restart, shut down: held, a quiet row under you ───────────
    Row {
        id: power
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Math.round(parent.height * 0.035) }
        spacing: 30
        opacity: view.shown(view.tPower) * view.mix(0.75, 1, view.f)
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

    LockCorner { shown: view.shown(view.tCorner) }

    // A click anywhere asks (and puts the keyboard back in the field).
    TapHandler { onTapped: p => { if (!powerConfirm.visible && !power.contains(power.mapFromItem(view, p.position))) view.ask(); } }
    // Keys a control Tab reached doesn't use: Esc or typing goes back to the field.
    Keys.onPressed: e => { view.wake(); if (entry.routeKey(e)) e.accepted = true; }
    Accessible.role: Accessible.Pane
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
            view.revealAt = avatar.mapToItem(view, avatar.width / 2, avatar.height / 2);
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
    ClippingRectangle {
        x: view.revealAt.x - width / 2; y: view.revealAt.y - height / 2
        width: 88; height: 88; radius: 44
        color: "transparent"
        visible: view.tReveal > 0
        opacity: 1 - Math.min(1, view.tReveal * 4)
        Image {
            anchors.fill: parent
            source: face.source
            sourceSize: Qt.size(176, 176)
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
        }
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
