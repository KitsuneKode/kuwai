// A power button on the login screen that acts only when held: a ring fills
// around it while you hold (0.8 s, linear: the deliberate part), drains
// quickly if you let go, and the label says what holding will do. A stray
// click ends nothing.
import QtQuick
import QtQuick.Shapes
import qs.config
import qs.components

Item {
    id: btn
    required property string glyph
    required property string label     // "Restart"
    required property string verb      // "restart": "Hold to restart"
    property color accent: Theme.accent
    signal fired()
    signal confirmRequested()
    property bool firedThisHold: false
    property real pulseScale: 1
    SequentialAnimation {
        id: confirmPulse
        NumberAnimation { target: btn; property: "pulseScale"; to: 1.04; duration: Theme.durInstant; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        NumberAnimation { target: btn; property: "pulseScale"; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    }
    function fireHeld() {
        if (!btn.holding) return;
        btn.held = 0;
        btn.firedThisHold = true;
        if (typeof Theme !== "undefined" && !Theme.reduceMotion && typeof confirmPulse !== "undefined") confirmPulse.restart();
        btn.fired();
    }

    readonly property real labelW: Math.max(restW.advanceWidth, holdW.advanceWidth)
    width: Math.max(64, Math.ceil(labelW))
    height: disc.height + Theme.s2 + lbl.implicitHeight
    TextMetrics { id: restW; font: lbl.font; text: btn.label }
    TextMetrics { id: holdW; font: lbl.font; text: "Hold to " + btn.verb }
    property real held: 0
    property bool keyboardHolding: false
    readonly property bool holding: press.pressed || keyboardHolding
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.description: "Hold Space or Enter to " + verb + ", or press to confirm first"
    Accessible.onPressAction: btn.askConfirm()
    function askConfirm() {
        btn.keyboardHolding = false;
        btn.confirmRequested();
    }
    function releaseHold() {
        const fired = btn.firedThisHold;
        btn.firedThisHold = false;
        return !fired;
    }
    Keys.onPressed: e => {
        if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
            if (!e.isAutoRepeat && !keyboardHolding) { firedThisHold = false; keyboardHolding = true; }
            e.accepted = true;
        }
    }
    Keys.onReleased: e => {
        if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
            if (!e.isAutoRepeat && keyboardHolding) {
                keyboardHolding = false;
                if (btn.releaseHold()) btn.askConfirm();
            }
            e.accepted = true;
        }
    }
    onActiveFocusChanged: if (!activeFocus) { keyboardHolding = false; firedThisHold = false; }
    FocusRing { cornerRadius: Theme.r2 }

    NumberAnimation {
        id: fill
        target: btn; property: "held"; to: 1
        onFinished: btn.fireHeld()
    }
    NumberAnimation { id: drain; target: btn; property: "held"; to: 0; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    onHoldingChanged: {
        if (holding) { drain.stop(); fill.duration = Math.round(Theme.holdMs * (1 - held)); fill.restart(); }
        else if (held < 1) { fill.stop(); drain.restart(); }
    }

    Item {
        id: disc
        anchors.horizontalCenter: parent.horizontalCenter
        width: 44; height: 44
        scale: (btn.holding ? Theme.pressScaleHold : 1) * btn.pulseScale
        Behavior on scale { NumberAnimation { duration: btn.holding ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: Qt.tint(Qt.rgba(1, 1, 1, over.hovered ? 0.2 : 0.12), Qt.alpha(btn.accent, btn.held * 0.7))
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, over.hovered ? 0.28 : 0.14)
            Behavior on color { enabled: !btn.holding && btn.held === 0; ColorAnimation { duration: Theme.colorMs } }
        }
        Shape {
            anchors.fill: parent
            visible: btn.held > 0
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: btn.accent; strokeWidth: 2.5; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                PathAngleArc { centerX: 22; centerY: 22; radiusX: 21; radiusY: 21; startAngle: -90; sweepAngle: 360 * btn.held }
            }
        }
        Icon {
            anchors.centerIn: parent
            color: "white"
            nerd: btn.glyph
            size: Theme.sp(18)
        }
    }
    Label {
        id: lbl
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
        text: btn.holding || btn.held > 0 ? "Hold to " + btn.verb : btn.label
        size: Theme.tSub; weight: Theme.wMedium
        color: Qt.rgba(1, 1, 1, Theme.contrast ? 1 : btn.holding ? 0.95 : over.hovered ? 0.94 : 0.78)
    }
    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
    TapHandler {
        id: press
        gesturePolicy: TapHandler.WithinBounds
        longPressThreshold: 10
        onPressedChanged: if (pressed) btn.firedThisHold = false
        onTapped: if (btn.releaseHold()) btn.askConfirm()
    }
}
