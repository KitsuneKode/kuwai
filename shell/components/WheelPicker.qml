import QtQuick
import qs.config
import "wheelPick.mjs" as W
import "../services/change.mjs" as Change
import "../services/controlsRegistry.mjs" as ControlRegistry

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
    property real inkWidth: width
    property real inkX: (width - inkWidth) / 2
    property string agentRef: ""
    property string agentPanel: ""
    property string agentGroup: ""
    property string agentConfirm: ""
    property bool agentSecret: false
    property bool agentHidden: false
    property bool agentUntrusted: false
    property string _regId: ""
    signal picked(int index)
    signal accepted()
    signal sideways(int by)
    signal changeRequested(var value, var details)

    readonly property int count: model ? model.length : 0
    readonly property int current: W.indexAt(pos.value, count, loop)
    readonly property bool moving: !pos.settled || area.dragging
    implicitWidth: Theme.sp(60)
    implicitHeight: rowH * rows
    clip: true
    activeFocusOnTab: true

    Accessible.role: Accessible.SpinBox
    Accessible.name: name
    Spoken { id: choice; live: wheel.activeFocus; text: (wheel.count ? String(wheel.model[wheel.current]) : "") + (wheel.unit ? " " + wheel.unit : "") }
    Accessible.onIncreaseAction: step(1)
    Accessible.onDecreaseAction: step(-1)

    property bool ticking: false
    Spring { id: pos; tier: wheel.ticking ? Theme.springFast : Theme.springModerate; epsilon: 0.002 }
    Component.onCompleted: {
        pos.snap(W.offsetFor(value, 0, count, loop));
        wheel._regId = ControlRegistry.registerControl(wheel, {
            role: "spinbox",
            name: () => wheel.name || wheel.Accessible.name,
            value: () => wheel.count ? String(wheel.model[wheel.current]) : wheel.value,
            enabled: () => wheel.enabled,
            actions: ["set", "increase", "decrease"],
            request: (v, r, s) => wheel.request(v, r, s),
            invokeAction: (act, args, src) => {
                if (act === "increase") return wheel.request(W.indexAt(W.stepBy(pos.target, 1, count, loop), count, loop), "program", src);
                if (act === "decrease") return wheel.request(W.indexAt(W.stepBy(pos.target, -1, count, loop), count, loop), "program", src);
                if (args && args.value !== undefined) return wheel.request(args.value, "program", src);
                return false;
            },
        });
    }
    Component.onDestruction: ControlRegistry.unregisterControl(wheel._regId)
    onValueChanged: {
        if (area.dragging || W.indexAt(pos.target, count, loop) === value) return;
        pos.target = W.offsetFor(value, pos.value, count, loop);
    }

    function request(nextVal, reason, source) {
        if (!wheel.enabled || count <= 0) return false;
        let idx = Number(nextVal);
        if (!Number.isFinite(idx) && wheel.model) {
            idx = wheel.model.indexOf(String(nextVal));
        }
        if (!Number.isFinite(idx) || idx < 0) return false;
        const target = W.offsetFor(Math.round(idx), pos.value, count, loop);
        const i = W.indexAt(target, count, loop);
        const details = Change.details(reason || "program", source || "person");
        wheel.changeRequested(i, details);
        if (details.cancelled) return false;
        go(target, undefined, true);
        return true;
    }

    function go(target, velocity, tick) {
        ticking = tick === true;
        if (velocity !== undefined) pos.velocity = velocity;
        pos.target = target;
        const i = W.indexAt(target, count, loop);
        if (i !== value) { value = i; picked(i); }
    }
    function step(by, tick) { go(W.stepBy(pos.target, by, count, loop), undefined, tick); }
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
        anchors.verticalCenter: parent.verticalCenter
        x: wheel.inkX
        width: wheel.inkWidth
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
            x: wheel.inkX
            width: wheel.inkWidth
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
        property real pressY: 0
        property real pressPos: 0
        property real acc: 0
        property real lastWheel: 0
        Fling { id: fling }
        onPressed: m => {
            wheel.forceActiveFocus(Qt.MouseFocusReason);
            pressY = m.y;
            pressPos = pos.value;
            fling.reset();
            fling.add(0, 0);
        }
        onPositionChanged: m => {
            if (!pressed) return;
            if (!dragging) {
                if (Math.abs(m.y - pressY) < Theme.s1) return;
                dragging = true;
                wheel.ticking = false;
                fromY = m.y;
                fromPos = pos.value;
                pos.snap(pos.value);
            }
            const dy = m.y - fromY;
            fling.add(0, -dy / wheel.rowH);
            pos.snap(W.rubber(fromPos - dy / wheel.rowH, wheel.count, wheel.loop));
        }
        onReleased: m => {
            if (!dragging) {
                wheel.pickRow(W.hitRow(pressY - wheel.height / 2, pressPos, pos.target, wheel.rowH, wheel.rows));
                return;
            }
            dragging = false;
            const v = fling.vy() * 1000;
            wheel.go(W.release(pos.value, v, wheel.count, wheel.loop), v);
        }
        onCanceled: { if (!dragging) return; dragging = false; wheel.go(W.release(pos.value, 0, wheel.count, wheel.loop), 0); }
        onWheel: w => {
            w.accepted = true;
            const smooth = W.continuous(w.pixelDelta.y, w.angleDelta.y, w.phase);
            const amount = smooth ? -w.pixelDelta.y / wheel.rowH : -w.angleDelta.y / W.NOTCH;
            const n = W.accumulate(acc, lastWheel, amount, Date.now());
            acc = n.acc;
            lastWheel = n.at;
            if (n.rows !== 0) wheel.step(n.rows, true);
        }
    }
}
