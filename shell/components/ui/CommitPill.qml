import QtQuick
import qs.config
import qs.components
import "../../services/commit.mjs" as Commit

FocusScope {
    id: c
    property string kind: "tap"
    property string text: ""
    property string armedText: "Press again"
    property string pendingText: "Undo"
    property bool enabled: true
    property bool primary: false
    property bool danger: false
    property int size: Theme.tSub
    property int armMs: Theme.undoMs
    property int undoMs: Theme.undoMs
    property var commit: Commit.initial(Commit.policy(kind, { holdMs: Theme.holdMs, undoMs: undoMs, armMs: armMs }))
    readonly property string phase: commit.phase
    readonly property bool armed: phase === "armed"
    readonly property bool pending: phase === "pending"
    property real drain: 0
    signal committed()
    signal staged()
    signal undone()
    signal cancelled()
    signal armedNow()

    onKindChanged: commit = Commit.initial(Commit.policy(kind, { holdMs: Theme.holdMs, undoMs: undoMs, armMs: armMs }))

    function press() { if (enabled) send("press"); }
    function undo() { return pending && send("undo") === "undo"; }
    function cancel() { send("cancel"); }
    function rearm() { clock.stop(); run.stop(); drain = 0; commit = Commit.reset(commit); }
    function send(event) {
        const now = Date.now();
        const r = Commit.step(commit, event, now);
        commit = r.state;
        schedule(now);
        if (r.effect === "commit") committed();
        else if (r.effect === "stage") staged();
        else if (r.effect === "undo") undone();
        else if (r.effect === "cancel") cancelled();
        else if (r.effect === "arm") armedNow();
        if (r.effect === "commit" && kind !== "undo" && !Theme.reduceMotion) pulse.restart();
        return r.effect;
    }
    function schedule(now) {
        const left = Commit.due(commit, now);
        run.stop();
        drain = commit.phase === "pending" ? Commit.progress(commit, now) : 0;
        if (left < 0) { clock.stop(); return; }
        clock.interval = Math.max(1, left);
        clock.restart();
        if (commit.phase === "pending") { run.duration = left; run.restart(); }
    }

    Timer { id: clock; onTriggered: c.send("timeout") }
    NumberAnimation { id: run; target: c; property: "drain"; to: 0 }
    onActiveFocusChanged: if (!activeFocus && armed) send("blur")

    HoverHandler {
        id: hover
        onHoveredChanged: if (c.pending) c.send(hovered ? "hoverIn" : "hoverOut")
    }

    implicitHeight: Theme.sp(28)
    implicitWidth: Math.max(Theme.sp(64), word.implicitWidth + Theme.sp(24))
    activeFocusOnTab: true

    property real pulseScale: 1
    SequentialAnimation {
        id: pulse
        NumberAnimation { target: c; property: "pulseScale"; to: 1.02; duration: Theme.durInstant; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        NumberAnimation { target: c; property: "pulseScale"; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    }

    readonly property color fillColor: !enabled ? Theme.wash(2)
        : armed || (danger && primary) ? Theme.redFill
        : primary ? Theme.blueFill
        : area.containsMouse ? Theme.wash(4) : Theme.wash(2)
    readonly property color ink: !enabled ? Theme.textTertiary
        : armed || primary ? Theme.contrastInk(fillColor)
        : Theme.textPrimary

    Item {
        id: plate
        anchors.fill: parent
        scale: (area.pressed ? Theme.pressScaleSmall : 1) * c.pulseScale
        Behavior on scale { NumberAnimation { duration: area.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: c.fillColor
            border.width: 1
            border.color: c.armed || c.primary ? Qt.lighter(c.fillColor, 1.3) : Theme.edge(3)
            Behavior on color { ColorAnimation { duration: Theme.colorMs } }
        }
        Item {
            visible: c.pending
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: plate.height / 2; rightMargin: plate.height / 2; bottomMargin: Theme.s1 / 2 }
            height: 1
            Rectangle { anchors.fill: parent; color: Theme.edge(2) }
            Rectangle { width: Math.round(parent.width * c.drain); height: 1; color: Theme.textSecondary }
        }
    }
    Label {
        id: word
        anchors.centerIn: parent
        text: c.armed ? c.armedText : c.pending ? c.pendingText : c.text
        size: c.size
        weight: Theme.wMedium
        color: c.ink
        tabular: true
    }
    MouseArea {
        id: area
        anchors.fill: parent
        enabled: c.enabled
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: c.pending ? c.undo() : c.press()
    }
    Keys.onPressed: e => {
        if (e.isAutoRepeat) return;
        if (e.key === Qt.Key_Z && (e.modifiers & Qt.ControlModifier)) { e.accepted = c.undo(); return; }
        if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
            if (c.pending) c.undo(); else c.press();
            e.accepted = true;
        } else if (e.key === Qt.Key_Escape && c.armed) {
            c.cancel();
            e.accepted = true;
        }
    }
    FocusRing { cornerRadius: c.height / 2 }
    Accessible.role: Accessible.Button
    Accessible.name: word.text
    Accessible.description: c.pending ? "Control+Z" : ""
    Accessible.onPressAction: c.pending ? c.undo() : c.press()
}
