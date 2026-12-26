import QtQuick
import qs.config
import qs.components
import "../../services/commit.mjs" as Commit

FocusScope {
    id: h
    property string text: "Hold to allow"
    property string settledText: ""
    property string targetKey: ""
    onTargetKeyChanged: if (prompt && prompt.active) prompt.active = false
    property bool enabled: true
    property int size: Theme.tBody
    property color fillTone: Theme.redFill
    property real held: 0
    property bool keyHolding: false
    readonly property bool fired: commit.phase === "done"
    readonly property bool settled: fired && settledText !== "" && settleClock.running
    property bool abandoned: false
    readonly property bool pressing: (area.pressed && !abandoned) || keyHolding
    function abort() {
        if (area.pressed) abandoned = true;
        if (commit.phase === "holding" || keyHolding) cancelHold("cancel");
    }
    onVisibleChanged: if (!visible) { abort(); prompt.active = false; }
    readonly property bool holding: enabled && !fired && pressing
    property var commit: Commit.initial(Commit.policy("hold", { holdMs: Theme.holdMs }))
    signal confirmed()

    function begin() { if (enabled && visible && !prompt.active) keyHolding = true; }
    function end() { keyHolding = false; }
    function rearm() { settleClock.stop(); commit = Commit.reset(commit); if (!holding) drain.restart(); }
    function send(event) {
        const r = Commit.step(commit, event, Date.now());
        commit = r.state;
        if (r.effect === "commit") {
            fill.stop();
            held = 1;
            if (!Theme.reduceMotion) confirmPulse.restart();
            settleClock.restart();
            h.confirmed();
        }
        return r.effect;
    }

    implicitHeight: Theme.sp(34)
    implicitWidth: Math.max(Theme.sp(88), Math.max(word.implicitWidth, doneWord.implicitWidth + Theme.sp(Theme.glyphS) + Theme.s1) + Theme.sp(30))
    activeFocusOnTab: true

    onPressingChanged: {
        if (fired) {
            if (!pressing && !settleClock.running) rearm();
        } else if (pressing && enabled) {
            drain.stop();
            commit = Commit.drained(commit, held);
            send("press");
            const left = Commit.due(commit, Date.now());
            fill.duration = Math.max(0, left);
            fill.restart();
            fireAt.interval = Math.max(1, left);
            fireAt.restart();
        } else if (commit.phase === "holding") {
            fireAt.stop();
            if (send(enabled ? "release" : "cancel") !== "commit") { fill.stop(); drain.restart(); }
        }
    }
    function cancelHold(event) {
        fireAt.stop();
        send(event);
        keyHolding = false;
        fill.stop();
        drain.restart();
    }
    onActiveFocusChanged: if (!activeFocus && keyHolding) cancelHold("blur")
    onEnabledChanged: if (!enabled) { abort(); prompt.active = false; }
    Timer { id: fireAt; onTriggered: if (h.holding) h.send("timeout") }
    Timer { id: settleClock; interval: Theme.copiedMs; onTriggered: if (!h.pressing) h.rearm() }
    property real pulseScale: 1
    SequentialAnimation {
        id: confirmPulse
        NumberAnimation { target: h; property: "pulseScale"; to: 1.035; duration: Theme.durInstant; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        NumberAnimation { target: h; property: "pulseScale"; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    }
    NumberAnimation { id: fill; target: h; property: "held"; to: 1 }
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
            color: Theme.raisedDrop
        }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: !h.enabled ? Theme.wash(2) : area.containsMouse ? Theme.raisedLit : Theme.raised
            border.width: 1
            border.color: Theme.edge(4)
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        }
        Item {
            id: bar
            width: Math.round(plate.width * h.held)
            height: plate.height
            clip: true
            visible: h.held > 0
            Rectangle {
                width: plate.width; height: plate.height
                radius: height / 2
                color: h.fillTone
            }
            Rectangle {
                visible: h.held > 0.01 && h.held < 0.999
                x: bar.width - width
                y: Math.round(plate.height * 0.18)
                width: 1
                height: plate.height - y * 2
                color: Qt.lighter(h.fillTone, 1.6)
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
        opacity: h.settled ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    }
    Row {
        anchors.centerIn: parent
        spacing: Theme.s1
        opacity: h.settled ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        Icon { anchors.verticalCenter: parent.verticalCenter; name: "check"; size: Theme.sp(Theme.glyphS); color: Theme.contrastInk(h.fillTone) }
        Label { id: doneWord; anchors.verticalCenter: parent.verticalCenter; text: h.settledText; size: h.size; weight: Theme.wMedium; color: Theme.contrastInk(h.fillTone) }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        enabled: h.enabled
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: h.abandoned = false
        onExited: if (pressed) h.abort()
        onCanceled: h.abort()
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
    Accessible.name: h.settled ? h.settledText : h.text
    Accessible.onPressAction: if (h.enabled && h.visible && !h.fired && !h.pressing) prompt.active = true
    Loader {
        id: prompt
        active: false
        sourceComponent: ConfirmationDialog {
            parent: h.Window.window?.contentItem ?? h
            returnFocus: h
            property string intended: ""
            title: intended + "?"
            confirmLabel: "Confirm"
            Component.onCompleted: {
                intended = (h.Accessible.name || h.text).replace(/^Hold to /i, "");
                open();
            }
            onConfirmed: {
                if (h.visible && h.enabled && !h.fired && intended === (h.Accessible.name || h.text).replace(/^Hold to /i, ""))
                    h.confirmed();
            }
            onClosed: prompt.active = false
        }
    }
}
