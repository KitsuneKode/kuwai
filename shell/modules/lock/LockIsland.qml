// The island on the lock screen. Mostly it isn't there: it opens out of a
// dot at the top for a moment and closes back into it.
//
//   locking     a padlock, its shackle snapping shut, then it goes
//   unlocking   the shackle springs open ("Unlocked"), then the screen lifts
//   a timer     the ring emptying, its name and what's left (as an iPhone's
//               lock screen keeps one); when it ends it swells once, "Done"
//   an alarm    its name and time, Snooze and Stop (services/Alarms): the one
//               thing on the lock screen you can answer without unlocking
//
// `lock` is the lock's state (Lock.qml: leaving); `preview` skips the
// locking moment (the off-screen render).
import QtQuick
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services

Item {
    id: island
    required property var lock
    property bool preview: false
    property bool entered: true
    property bool resting: false
    property bool hush: false
    readonly property var origin: preview ? null : Island.lockedFrom[screenName] || null
    readonly property var home: preview ? null : Island.restShapes[screenName] || null
    property bool morphing: false
    property real landing: 0
    SequentialAnimation {
        id: land
        PauseAnimation { duration: Theme.unlockLeadMs + Theme.unlockMs / 2 }
        NumberAnimation { target: island; property: "landing"; from: 0; to: 1; duration: Theme.unlockMs / 2; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    }
    property string screenName: ""
    readonly property bool notch: Settings.islandFor(screenName).notch
    anchors.horizontalCenter: parent.horizontalCenter
    y: island.notch ? 0 : 10
    width: pill.width; height: pill.height
    readonly property real move: Theme.reduceMotion ? 0 : 1

    // ── What it shows ────────────────────────────────────────────────────
    property bool locking: false
    Timer { id: lockedFor; interval: 1500; onTriggered: { island.locking = false; island.morphing = false; } }
    function lockMoment() { if (preview || !entered || lock && lock.leaving) return; morphing = !!origin && origin.h > 0 && !Theme.reduceMotion; locking = true; shackleDown.restart(); lockedFor.restart(); }
    onEnteredChanged: lockMoment()
    Component.onCompleted: lockMoment()
    readonly property bool unlocking: !!lock && lock.leaving

    property var done: null
    Connections { target: Timers; function onFinished(t) { island.done = t; doneFor.restart(); if (!Saver.screensOff) island.swellOnce(); } }
    Timer { id: doneFor; interval: 4000; onTriggered: island.done = null }
    readonly property var timer: done || Timers.next
    property var last: null
    onTimerChanged: if (timer) last = timer

    property var peeked: null
    readonly property var peek: peeked && !peeked.discard ? peeked : null
    Timer { id: peekFor; interval: Theme.lockPeekMs; onTriggered: island.peeked = null }
    Connections { target: Notifs; function onArrived(item) { island.offer(item); } }
    Connections { target: Saver; function onScreensOffChanged() { if (Saver.screensOff) { island.peeked = null; peekFor.stop(); } } }
    function offer(i) {
        if (preview || Saver.screensOff || !Notifs.notable(i)) return;
        if (!Notifs.urgent(i) && (resting || hush || Notifs.muted)) return;
        peeked = i;
        peekFor.restart();
        swellOnce();
    }
    function stagePeek(i) {
        if (!preview) return;
        peeked = i || null;
    }
    function peekTitle(i) {
        if (!i || Notifs.lockHidden(i) || Notifs.otpOf(i) !== "" || Notifs.otpLikely(i)) return "";
        return String(i.title || "").replace(/\s+/g, " ").trim();
    }
    readonly property bool lifts: !!done || (!!peek && Notifs.urgent(peek))

    readonly property string mode: unlocking ? "unlock" : locking ? "lock" : Alarms.ringing ? "alarm" : peek ? "notif" : timer ? "timer" : ""
    property string drawn: ""
    property var shownPeek: null
    onPeekChanged: if (peek) shownPeek = peek
    onModeChanged: { if (mode) drawn = mode; if (mode === "alarm") swellOnce(); }
    onUnlockingChanged: { land.stop(); landing = 0; if (unlocking) { morphing = false; shackleUp.restart(); swellOnce(); if (home && home.h > 0 && !Theme.reduceMotion) land.restart(); } }
    function swellOnce() { if (!Theme.reduceMotion) bump.restart(); }

    Spring { id: open; tier: Theme.springSlow; target: island.mode ? 1 : 0 }
    readonly property real o: Theme.reduceMotion ? (mode ? 1 : 0) : Math.max(0, open.value)
    visible: o > 0.01 || morphing

    SequentialAnimation {
        id: bump
        NumberAnimation { target: pill; property: "swell"; to: 1; duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        NumberAnimation { target: pill; property: "swell"; to: 0; duration: Theme.pulseMs; easing.type: Easing.OutBack; easing.overshoot: 1.2 }   // a small swell back (critical damping elsewhere; rare moment)
    }

    // ── The padlock: drawn, so the shackle can move ──────────────────────
    // shackle: 0 shut, 1 open (lifted, swung out on its right leg).
    property real shackle: preview ? 0 : 1
    SequentialAnimation {
        id: shackleDown
        PropertyAction { target: island; property: "shackle"; value: 1 }
        PauseAnimation { duration: Theme.shackleWaitMs }
        NumberAnimation { target: island; property: "shackle"; to: 0; duration: Theme.shackleShutMs; easing.type: Easing.OutBack; easing.overshoot: 1.4 }   // the click shut: ~7%, not a rubber band
    }
    SequentialAnimation {
        id: shackleUp
        PropertyAction { target: island; property: "shackle"; value: 0 }
        PauseAnimation { duration: Theme.shackleOpenWaitMs }
        NumberAnimation { target: island; property: "shackle"; to: 1; duration: Theme.shackleOpenMs; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
    }
    component Padlock: Item {
        id: pad
        property color ink: "white"
        width: 16; height: 20
        // The shackle: a U, lifting and swinging out about its right leg.
        Item {
            x: 2; y: 1
            width: 12; height: 12
            transform: [
                Rotation { origin.x: 10.5; origin.y: 12; angle: -28 * island.shackle * island.move },
                Translate { y: -4 * island.shackle * island.move }
            ]
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: "transparent"
                border.width: 2.2
                border.color: pad.ink
            }
        }
        Rectangle {
            x: 0; y: 8
            width: 16; height: 12; radius: 3.5
            color: pad.ink
        }
    }

    // ── The pill ─────────────────────────────────────────────────────────
    Item {
        id: pill
        property real swell: 0
        readonly property bool notch: island.notch
        readonly property real full: row.implicitWidth + 28
        anchors.horizontalCenter: parent.horizontalCenter
        readonly property real seed: island.morphing ? island.origin.w : 34
        readonly property real tall: Math.max(notch ? 34 : 36, row.implicitHeight + (notch ? 18 : 16))
        readonly property real p: Math.min(1, island.o)
        width: (seed + (full - seed) * p + swell * 14) * (1 - island.landing) + (island.home ? island.home.w : 0) * island.landing
        height: ((island.morphing ? island.origin.h + (tall - island.origin.h) * p : tall) + swell * 4) * (1 - island.landing) + (island.home ? island.home.h : 0) * island.landing
        Behavior on width { enabled: island.o >= 1 && !Theme.reduceMotion; NumberAnimation { duration: Theme.settleMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        transform: Translate { y: island.morphing ? 0 : -(1 - pill.p) * 14 * island.move }
        opacity: island.morphing ? 1 : Math.min(1, island.o * 2)

        Rectangle { visible: !pill.notch; anchors.fill: parent; radius: height / 2; color: "black" }
        NotchShape { visible: pill.notch; x: -ear; w: pill.width; h: pill.height; ear: 9; radius: Theme.r3; fill: "black" }

        Item {
            anchors.fill: parent
            clip: true
            Row {
                id: row
                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: pill.notch ? 9 : 8 }
                spacing: 9
                opacity: Math.max(0, (island.o - 0.45) / 0.55) * (1 - island.landing)

                // Locking, unlocking.
                Padlock {
                    visible: island.drawn === "lock" || island.drawn === "unlock"
                    anchors.verticalCenter: parent.verticalCenter
                    ink: island.drawn === "unlock" ? Theme.positive : "white"
                }
                Label {
                    visible: island.drawn === "unlock"
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Unlocked"
                    size: Theme.tBody; weight: Theme.wSemibold
                    color: Theme.positive
                }

                // An alarm, ringing.
                Icon {
                    visible: island.drawn === "alarm"
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.orange
                    name: "alarm"
                    size: Theme.glyphS
                }
                Label {
                    visible: island.drawn === "alarm"
                    anchors.verticalCenter: parent.verticalCenter
                    text: Alarms.ringing ? Alarms.ringing.label : ""
                    size: Theme.tBody; weight: Theme.wSemibold
                }
                Repeater {
                    model: island.drawn === "alarm" ? [{ id: "snooze", text: "Snooze" }, { id: "stop", text: "Stop" }] : []
                    Rectangle {
                        required property var modelData
                        anchors.verticalCenter: parent.verticalCenter
                        width: actLabel.implicitWidth + 22; height: 24; radius: Theme.r2
                        color: modelData.id === "stop" ? Qt.alpha(Theme.orange, actArea.containsMouse ? 0.95 : 0.85) : actArea.containsMouse ? Theme.pillHover : Theme.pill
                        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                        scale: actArea.pressed ? Theme.pressScale : 1
                        Behavior on scale { NumberAnimation { duration: actArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        Label { id: actLabel; anchors.centerIn: parent; text: parent.modelData.text; size: Theme.tSub; weight: Theme.wSemibold; color: parent.modelData.id === "stop" ? Theme.inkOnLight : Theme.textPrimary }
                        MouseArea { id: actArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: parent.modelData.id === "stop" ? Alarms.stop() : Alarms.snooze(9) }
                        activeFocusOnTab: !island.preview
                        Keys.onPressed: e => {
                            if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                                modelData.id === "stop" ? Alarms.stop() : Alarms.snooze(9);
                                e.accepted = true;
                            }
                        }
                        FocusRing {}
                        Accessible.role: Accessible.Button
                        Accessible.name: modelData.text + " the alarm"
                        Accessible.onPressAction: modelData.id === "stop" ? Alarms.stop() : Alarms.snooze(9)
                    }
                }

                Item {
                    visible: island.drawn === "notif"
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.sp(20); height: width
                    ClippingRectangle {
                        anchors.fill: parent
                        radius: width / 4
                        color: "transparent"
                        visible: peekIcon.status === Image.Ready
                        Image {
                            id: peekIcon
                            anchors.fill: parent
                            source: !island.shownPeek ? "" : Notifs.lockHidden(island.shownPeek) ? NotifAdapters.iconForApp(island.shownPeek.app || "") : NotifAdapters.resolveIcon(island.shownPeek)
                            sourceSize: Qt.size(40, 40)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            mipmap: true
                        }
                    }
                    Icon {
                        anchors.centerIn: parent
                        visible: peekIcon.status !== Image.Ready
                        name: Notifs.urgent(island.shownPeek) ? "warning" : "bell"
                        color: Notifs.urgent(island.shownPeek) ? Theme.red : "white"
                        size: Theme.glyphS
                    }
                }
                Label {
                    visible: island.drawn === "notif"
                    anchors.verticalCenter: parent.verticalCenter
                    text: island.shownPeek ? island.shownPeek.app || "Notification" : ""
                    size: Theme.tBody; weight: Theme.wSemibold
                }
                Label {
                    visible: island.drawn === "notif" && text !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, Theme.sp(220))
                    elide: Text.ElideRight
                    text: island.peekTitle(island.shownPeek)
                    size: Theme.tBody; weight: Theme.wMedium
                    color: Qt.rgba(1, 1, 1, 0.75)
                }

                // A timer.
                StatRing {
                    visible: island.drawn === "timer"
                    anchors.verticalCenter: parent.verticalCenter
                    size: Theme.glyphM; stroke: 2.5
                    value: island.done ? 1 : Timers.fraction(island.last)
                    color: island.done ? Theme.positive : Theme.orange
                    text: ""; label: ""
                }
                Label {
                    visible: island.drawn === "timer"
                    anchors.verticalCenter: parent.verticalCenter
                    text: island.last ? island.last.label : ""
                    size: Theme.tBody; weight: Theme.wMedium
                    color: Qt.rgba(1, 1, 1, 0.75)
                }
                Label {
                    visible: island.drawn === "timer"
                    anchors.verticalCenter: parent.verticalCenter
                    text: island.done ? "Done" : island.last ? Timers.clock(Timers.remaining(island.last)) : ""
                    size: Theme.tBody; weight: Theme.wSemibold; rounded: true
                    color: island.done ? Theme.positive : Theme.orange
                    tabular: true
                }
            }
        }
    }
}
