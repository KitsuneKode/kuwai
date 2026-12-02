import QtQuick
import qs.config
import qs.components

FocusScope {
    id: h
    property string text: "Hold to allow"
    property bool enabled: true
    property int size: Theme.tBody
    property color fillTone: Theme.redFill
    property real held: 0
    property bool keyHolding: false
    property bool fired: false
    readonly property bool holding: enabled && (area.pressed || keyHolding)
    signal confirmed()

    function begin() { if (enabled) keyHolding = true; }
    function end() { keyHolding = false; }

    implicitHeight: Theme.sp(34)
    implicitWidth: Math.max(Theme.sp(88), word.implicitWidth + Theme.sp(30))
    activeFocusOnTab: true

    onHoldingChanged: {
        if (holding) {
            fired = false;
            drain.stop();
            fill.duration = Math.round(Theme.holdMs * (1 - held));
            fill.restart();
        } else {
            fill.stop();
            drain.restart();
        }
    }
    onActiveFocusChanged: if (!activeFocus) keyHolding = false
    property real pulseScale: 1
    SequentialAnimation {
        id: confirmPulse
        NumberAnimation { target: h; property: "pulseScale"; to: 1.035; duration: Theme.durInstant; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        NumberAnimation { target: h; property: "pulseScale"; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    }
    NumberAnimation {
        id: fill
        target: h; property: "held"; to: 1
        onFinished: if (h.holding && h.held >= 1 && !h.fired) { h.fired = true; if (!Theme.reduceMotion) confirmPulse.restart(); h.confirmed(); }
    }
    NumberAnimation { id: drain; target: h; property: "held"; to: 0; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }

    Item {
        id: plate
        anchors.fill: parent
        scale: (h.holding ? Theme.pressScale : 1) * h.pulseScale
        Behavior on scale { NumberAnimation { duration: h.holding ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        Rectangle {
            y: 1
            width: plate.width; height: plate.height
            radius: height / 2
            visible: h.enabled
            color: Theme.cardDrop
        }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: !h.enabled ? Theme.wash(2) : area.containsMouse ? Theme.wash(4) : Theme.wash(2)
            border.width: 1
            border.color: Theme.edge(4)
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        }
        Item {
            width: Math.round(plate.width * h.held)
            height: plate.height
            clip: true
            visible: h.held > 0
            Rectangle {
                width: plate.width; height: plate.height
                radius: height / 2
                color: h.fillTone
            }
        }
    }
    Label {
        id: word
        anchors.centerIn: parent
        text: h.text
        size: h.size
        weight: Theme.wMedium
        color: h.enabled ? Theme.textPrimary : Theme.textTertiary
    }
    MouseArea {
        id: area
        anchors.fill: parent
        enabled: h.enabled
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
    }
    Keys.onPressed: e => {
        if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
            if (!e.isAutoRepeat) h.begin();
            e.accepted = true;
        }
    }
    Keys.onReleased: e => {
        if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
            if (!e.isAutoRepeat) h.end();
            e.accepted = true;
        }
    }
    FocusRing { cornerRadius: h.height / 2 }
    Accessible.role: Accessible.Button
    Accessible.name: h.text
    Accessible.onPressAction: if (h.enabled) h.confirmed()
}
