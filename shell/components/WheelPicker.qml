import QtQuick
import qs.config
import "wheelPick.mjs" as W

Item {
    id: wheel
    property var model: []
    property int value: 0
    property bool loop: false
    property string name: ""
    property string unit: ""
    property real rowH: Theme.sp(36)
    property int labelSize: Theme.tTitle2
    property int rows: 5
    signal picked(int index)
    signal accepted()
    signal sideways(int by)

    readonly property int count: model ? model.length : 0
    readonly property int current: W.indexAt(pos.value, count, loop)
    readonly property bool moving: !pos.settled || area.dragging
    implicitWidth: Theme.sp(60)
    implicitHeight: rowH * rows
    clip: true
    activeFocusOnTab: true

    Accessible.role: Accessible.SpinBox
    Accessible.name: name
    Accessible.description: (count ? String(model[current]) : "") + (unit ? " " + unit : "")
    Accessible.onIncreaseAction: step(1)
    Accessible.onDecreaseAction: step(-1)

    Spring { id: pos; tier: Theme.springModerate; epsilon: 0.002 }
    Component.onCompleted: pos.snap(W.offsetFor(value, 0, count, loop))
    onValueChanged: {
        if (area.dragging || W.indexAt(pos.target, count, loop) === value) return;
        pos.target = W.offsetFor(value, pos.value, count, loop);
    }

    function go(target, velocity) {
        if (velocity !== undefined) pos.velocity = velocity;
        pos.target = target;
        const i = W.indexAt(target, count, loop);
        if (i !== value) { value = i; picked(i); }
    }
    function step(by) { go(W.stepBy(pos.target, by, count, loop)); }
    function pickRow(i) { go(pos.value + W.delta(W.indexAt(i, count, loop), pos.value, count, loop)); }

    Keys.onPressed: e => {
        const k = e.key;
        if (k === Qt.Key_Up) step(-1);
        else if (k === Qt.Key_Down) step(1);
        else if (k === Qt.Key_PageUp) step(-5);
        else if (k === Qt.Key_PageDown) step(5);
        else if (k === Qt.Key_Home && !loop) go(0);
        else if (k === Qt.Key_End && !loop) go(count - 1);
        else if (k === Qt.Key_Return || k === Qt.Key_Enter) accepted();
        else if (k === Qt.Key_Left) sideways(-1);
        else if (k === Qt.Key_Right) sideways(1);
        else return;
        e.accepted = true;
    }

    Item {
        id: band
        anchors.centerIn: parent
        width: parent.width
        height: wheel.rowH
        FocusRing { focusOf: wheel; cornerRadius: Theme.r2 }
    }

    Repeater {
        model: wheel.rows + 4
        Label {
            id: row
            required property int index
            readonly property int slot: Math.round(pos.value) + index - Math.floor((wheel.rows + 4) / 2)
            readonly property bool real: wheel.loop || (slot >= 0 && slot < wheel.count)
            readonly property real d: slot - pos.value
            readonly property var look: W.rowLook(d, wheel.rowH, wheel.rows)
            visible: real && look.shown && wheel.count > 0
            width: wheel.width
            height: wheel.rowH
            y: (wheel.height - wheel.rowH) / 2 + look.y
            opacity: look.opacity
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: real && wheel.count ? String(wheel.model[W.wrap(slot, wheel.count)]) : ""
            size: wheel.labelSize
            weight: Math.abs(d) < 0.5 ? Theme.wSemibold : Theme.wRegular
            color: Math.abs(d) < 0.5 ? Theme.textPrimary : Theme.textSecondary
            tabular: true
            rounded: true
            transform: Scale { origin.y: wheel.rowH / 2; yScale: Math.max(0.01, row.look.scale) }
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
        preventStealing: true
        property bool dragging: false
        property real fromY: 0
        property real fromPos: 0
        property real acc: 0
        Fling { id: fling }
        onPressed: m => {
            wheel.forceActiveFocus(Qt.MouseFocusReason);
            fromY = m.y;
            fromPos = pos.value;
            fling.reset();
            fling.add(0, 0);
            pos.snap(pos.value);
        }
        onPositionChanged: m => {
            if (!pressed) return;
            const dy = m.y - fromY;
            if (!dragging && Math.abs(dy) < Theme.s1) return;
            dragging = true;
            fling.add(0, -dy / wheel.rowH);
            pos.snap(W.rubber(fromPos - dy / wheel.rowH, wheel.count, wheel.loop));
        }
        onReleased: m => {
            if (!dragging) {
                const dy = m.y - wheel.height / 2;
                const r = wheel.rowH / (W.STEP_DEG * Math.PI / 180);
                const theta = Math.asin(Math.max(-1, Math.min(1, dy / r))) * 180 / Math.PI;
                wheel.pickRow(Math.round(pos.value + theta / W.STEP_DEG));
                return;
            }
            dragging = false;
            const v = fling.vy() * 1000;
            wheel.go(W.release(pos.value, v, wheel.count, wheel.loop), v);
        }
        onCanceled: { dragging = false; wheel.go(W.release(pos.value, 0, wheel.count, wheel.loop), 0); }
        onWheel: w => {
            w.accepted = true;
            if (w.pixelDelta.y !== 0) {
                pos.snap(W.rubber(pos.value - w.pixelDelta.y / wheel.rowH, wheel.count, wheel.loop));
                settleTrack.restart();
                return;
            }
            const n = W.notches(acc, -w.angleDelta.y);
            acc = n.acc;
            if (n.rows !== 0) wheel.step(n.rows);
        }
        Timer { id: settleTrack; interval: Theme.glideMs; onTriggered: wheel.go(W.release(pos.value, 0, wheel.count, wheel.loop), 0) }
    }
}
