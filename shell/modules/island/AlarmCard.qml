// An alarm ringing, a reminder due, or a timer done, grown out of the island
// (Moments.card with kind "alarm" | "reminder" | "timer"), as the Dynamic
// Island does for an iPhone alarm: the mark on the left, what it is and
// when, and the two answers on the right. It stays until answered (an
// alarm) or folds away after a while (a reminder lands in the center then).
//
//   card: { key, kind, title, sub, id, act: { primary: [label, fn], secondary: [label, fn] } }
//
// Motion: rare (a few times a day) and asking for attention, so it may
// move, but calmly and only while it asks.
//   in        the mark comes up from 0.9 (300 ms ease-out), the title then the
//             line under it rise 4 px (260 ms, 50 ms apart), the buttons last
//   alarm     the bell rings: a damped swing (±16° → 0 over 700 ms), a ring of
//             light breathing out of the disc with each swing, every 1.4 s
//   reminder  the disc's ring fills once (480 ms) and the bell swings once
//   timer     the ring fills, the tick lands
//   press     buttons sink to 0.96 (Theme.pressMs)
// Reduced motion: no swinging or breathing; the island's fade alone.
import QtQuick
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services

Item {
    id: card
    required property var item
    required property var bar
    implicitWidth: Theme.cardW
    implicitHeight: stacked ? Theme.s4 * 2 + words.implicitHeight + Theme.s3 + acts.implicitHeight : Math.max(84, words.implicitHeight + Theme.s5)
    readonly property bool stacked: (asks || kind === "update") && width - mark.x - mark.width - 14 - 12 - acts.implicitWidth - 16 < Theme.sp(120)

    readonly property string kind: item ? item.kind || "" : ""
    readonly property color tone: kind === "timer" || (kind === "update" && (!item || item.ok !== false)) ? Theme.green : Theme.orange
    readonly property bool ringing: kind === "alarm"
    readonly property bool asks: kind === "meeting"
    readonly property bool calm: Theme.reduceMotion

    property real enter: 1
    property real line1: 1
    property real line2: 1
    property real actsIn: 1
    property real swing: 0          // the bell's angle, degrees
    // The keyboard (Super+Ctrl+↵, Island.cardKeys): the answer (Stop, Done)
    // takes it; Tab or ←→ reach the other, ↵ presses, Esc gives it back.
    function focusFirst() { if (Island.cardKeys && visible) (priBtn.visible ? priBtn : secBtn).forceActiveFocus(Qt.TabFocusReason); }
    Connections { target: Island; function onCardKeysChanged() { if (Island.cardKeys) Qt.callLater(card.focusFirst); } }
    Component.onCompleted: if (Island.cardKeys) Qt.callLater(card.focusFirst)
    Keys.forwardTo: [presses]
    PressKeys { id: presses; arrows: true }
    Keys.onEscapePressed: Island.cardKeys = false
    property real breathe: 1        // the ring of light: 0 at the disc → 1 gone
    property real fill: 1           // the disc's ring (reminder, timer)

    property string shownKey: ""
    onItemChanged: {
        if (!item || item.key + item.id === shownKey) return;
        shownKey = item.key + item.id;
        entering.stop(); ringOnce.stop();
        if (calm) { enter = 1; line1 = 1; line2 = 1; actsIn = 1; fill = 1; swing = 0; breathe = 1; return; }
        enter = 0; line1 = 0; line2 = 0; actsIn = 0; fill = ringing ? 1 : 0;
        entering.restart();
        if (!ringing) ringOnce.restart();
    }

    readonly property var ease: Theme.easeOut
    ParallelAnimation {
        id: entering
        SequentialAnimation {
            PauseAnimation { duration: Theme.handoffMs * 2 }
            NumberAnimation { target: card; property: "enter"; to: 1; duration: Theme.cardInMs; easing.type: Easing.BezierSpline; easing.bezierCurve: card.ease }
        }
        SequentialAnimation {
            PauseAnimation { duration: Theme.handoffMs * 4 }
            NumberAnimation { target: card; property: "line1"; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: card.ease }
        }
        SequentialAnimation {
            PauseAnimation { duration: Theme.handoffMs * 4 }
            NumberAnimation { target: card; property: "line2"; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: card.ease }
        }
        SequentialAnimation {
            PauseAnimation { duration: Theme.handoffMs * 4 }
            NumberAnimation { target: card; property: "actsIn"; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: card.ease }
        }
    }
    // A reminder or a timer: the ring fills, the bell swings once.
    SequentialAnimation {
        id: ringOnce
        PauseAnimation { duration: Theme.enterMs }
        NumberAnimation { target: card; property: "fill"; to: 1; duration: Theme.ringDrawMs; easing.type: Easing.BezierSpline; easing.bezierCurve: card.ease }
        ScriptAction { script: if (card.kind === "reminder") swingOnce.restart() }
    }
    // One swing: out, back past the middle, settling (a damped pendulum).
    SequentialAnimation {
        id: swingOnce
        NumberAnimation { target: card; property: "swing"; to: 16; duration: Theme.swingMs * 0.13; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        NumberAnimation { target: card; property: "swing"; to: -12; duration: Theme.swingMs * 0.21; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
        NumberAnimation { target: card; property: "swing"; to: 8; duration: Theme.swingMs * 0.2; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
        NumberAnimation { target: card; property: "swing"; to: -4; duration: Theme.swingMs * 0.19; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
        NumberAnimation { target: card; property: "swing"; to: 0; duration: Theme.swingMs * 0.27; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    }
    // An alarm: swing and breathe, again, while it rings and the card shows.
    Timer {
        interval: 1400; repeat: true; triggeredOnStart: true
        running: card.ringing && !card.calm && card.visible && !cardHover.hovered
        onTriggered: { swingOnce.restart(); breath.restart(); }
    }
    NumberAnimation { id: breath; target: card; property: "breathe"; from: 0; to: 1; duration: Theme.breathOutMs; easing.type: Easing.BezierSpline; easing.bezierCurve: card.ease }

    HoverHandler { id: cardHover; onHoveredChanged: Moments.cardHeld = hovered || Island.cardKeys }

    // ── The mark ─────────────────────────────────────────────────────────
    Item {
        id: mark
        x: 16; anchors.verticalCenter: card.stacked ? words.verticalCenter : parent.verticalCenter
        width: 52; height: 52
        opacity: card.enter
        scale: 0.9 + 0.1 * card.enter

        // The light breathing out of it.
        Rectangle {
            anchors.centerIn: parent
            width: parent.width * (1 + 0.45 * card.breathe); height: width; radius: width / 2
            color: "transparent"
            border.width: 2
            border.color: Qt.alpha(card.tone, 0.55 * (1 - card.breathe))
            visible: card.ringing && !card.calm
        }
        readonly property string source: card.item && card.item.source ? card.item.source : ""
        readonly property bool pictured: source !== "" && appIcon.status !== Image.Error
        IconImage {
            id: appIcon
            visible: mark.pictured
            anchors.fill: parent
            source: mark.source
            asynchronous: true
            mipmap: true
        }
        Rectangle {
            visible: mark.pictured
            anchors { right: parent.right; bottom: parent.bottom; margins: -Theme.s1 }
            width: Theme.sp(20); height: width; radius: width / 2
            color: Theme.green
            border.width: 2
            border.color: Theme.notchFill
            opacity: card.fill
            scale: 0.6 + 0.4 * card.fill
            Icon { anchors.centerIn: parent; name: "check"; size: Theme.sp(Theme.glyphS - 2); color: Theme.inkOnFill(Theme.green); active: true }
        }
        Rectangle {
            visible: !mark.pictured
            anchors.fill: parent
            radius: width / 2
            color: Theme.tint(card.tone, 0.2)
        }
        StatRing {
            anchors.centerIn: parent
            visible: !card.ringing && !mark.pictured
            size: mark.width; stroke: 2.5
            value: card.fill
            color: card.tone
            text: ""; label: ""
        }
        Icon {
            visible: !mark.pictured
            anchors.centerIn: parent
            name: card.item && card.item.icon ? card.item.icon : card.kind === "timer" ? "check" : card.kind === "update" ? (card.item && card.item.ok === false ? "warning" : "check") : card.kind === "reminder" ? "bell" : card.kind === "meeting" ? "microphone" : "alarm"
            size: Theme.sp(24)
            color: card.tone
            // The bell swings from its top, where it would hang.
            transform: Rotation { origin.x: 13; origin.y: 4; angle: card.swing }
        }
    }

    // ── What and when ────────────────────────────────────────────────────
    Column {
        id: words
        anchors.top: card.stacked ? parent.top : undefined
        anchors.topMargin: Theme.s4
        anchors { left: mark.right; leftMargin: 14; right: card.stacked ? parent.right : acts.left; rightMargin: card.stacked ? 16 : 12; verticalCenter: card.stacked ? undefined : parent.verticalCenter }
        spacing: 3
        Label {
            width: parent.width; elide: Text.ElideRight
            wrapMode: Text.Wrap; maximumLineCount: 2
            text: card.item ? card.item.title || "" : ""
            size: Theme.tHeadline; weight: Theme.wSemibold
            opacity: card.line1
            transform: Translate { y: 4 * (1 - card.line1) }
        }
        Label {
            width: parent.width; elide: Text.ElideRight
            wrapMode: Text.Wrap; maximumLineCount: 2
            text: card.item ? card.item.sub || "" : ""
            size: Theme.tBody; weight: Theme.wMedium; rounded: true
            color: card.asks ? Theme.textSecondary : card.tone
            tabular: true
            opacity: card.line2
            transform: Translate { y: 4 * (1 - card.line2) }
        }
    }

    // ── The answers ──────────────────────────────────────────────────────
    // Secondary: a tinted capsule (Snooze, Later; plain text for a meeting's Not now). Primary: a round
    // button (Stop ✕, Done ✓), grey like iOS's stop, or a meeting's labelled ● Record capsule.
    Row {
        id: acts
        anchors {
            right: parent.right; rightMargin: 16
            top: card.stacked ? words.bottom : undefined
            topMargin: Theme.s3
            verticalCenter: card.stacked ? undefined : parent.verticalCenter
        }
        spacing: 10
        opacity: card.actsIn
        transform: Translate { x: 6 * (1 - card.actsIn) }
        readonly property var a: card.item && card.item.act ? card.item.act : ({})
        function answer(which) {
            const p = acts.a[which];
            if (!p) return;
            const cur = card.item;
            Island.cardKeys = false;
            const f = p[1];
            f();
            if (Moments.card === cur) Moments.dropCard();
        }

        Rectangle {
            visible: !!acts.a.secondary
            anchors.verticalCenter: parent.verticalCenter
            width: secLabel.implicitWidth + 28; height: 40; radius: 20
            color: card.asks ? (secArea.containsMouse ? Theme.wash(2) : "transparent") : Theme.tint(card.tone, secArea.containsMouse ? 0.34 : 0.24)
            scale: secArea.pressed ? Theme.pressScaleSmall : 1
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            Behavior on scale { NumberAnimation { duration: secArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            Label { id: secLabel; anchors.centerIn: parent; text: acts.a.secondary ? acts.a.secondary[0] : ""; size: Theme.tCallout; weight: card.asks ? Theme.wMedium : Theme.wSemibold; color: card.asks ? Theme.textSecondary : card.tone }
            MouseArea { id: secArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: acts.answer("secondary") }
            id: secBtn
            activeFocusOnTab: visible && Island.cardKeys
            FocusRing {}
            Accessible.role: Accessible.Button
            Accessible.name: acts.a.secondary ? acts.a.secondary[0] : ""
            Accessible.onPressAction: acts.answer("secondary")
        }
        Rectangle {
            visible: !!acts.a.primary
            anchors.verticalCenter: parent.verticalCenter
            readonly property bool named: card.asks || (card.kind === "update" && ["Later", "Open", "Put left"].includes(acts.a.primary?.[0] || ""))
            width: named ? record.implicitWidth + Theme.s5 : 40; height: 40; radius: 20
            color: priArea.containsMouse ? Theme.knobHover : Theme.knob
            scale: priArea.pressed ? Theme.pressScaleSmall : 1
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            Behavior on scale { NumberAnimation { duration: priArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            Icon {
                visible: !priBtn.named
                anchors.centerIn: parent
                color: Theme.textPrimary
                name: acts.a.primary ? ({ "Done": "check", "Keep": "check", "Next phase": "skip-forward" })[acts.a.primary[0]] || "x" : "x"
                size: Theme.sp(20)
            }
            Row {
                id: record
                visible: priBtn.named
                anchors.centerIn: parent
                spacing: Theme.s2
                Rectangle { visible: card.asks; anchors.verticalCenter: parent.verticalCenter; width: Theme.sp(Theme.s2 + 2); height: width; radius: width / 2; color: Theme.red }
                Label { anchors.verticalCenter: parent.verticalCenter; text: acts.a.primary ? acts.a.primary[0] : ""; size: Theme.tCallout; weight: Theme.wSemibold }
            }
            MouseArea { id: priArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: acts.answer("primary") }
            id: priBtn
            activeFocusOnTab: visible && Island.cardKeys
            FocusRing {}
            Accessible.role: Accessible.Button
            Accessible.name: acts.a.primary ? acts.a.primary[0] : ""
            Accessible.onPressAction: acts.answer("primary")
        }
    }
}
