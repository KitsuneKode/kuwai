import QtQuick
import qs.config
import "islandCarousel.mjs" as Carousel

Timer {
    id: rotation
    required property var host
    required property bool available
    readonly property string mode: Settings.pillRotation
    readonly property var stacks: host?.arrangement?.stacks ?? ({})
    readonly property string signature: !host ? "[]" : JSON.stringify([-1, 1, 0].map(side =>
        (stacks[side]?.members || []).map(k => [k, host.urgentKeys.includes(k),
            k === "agents" ? host.agentsStatus : k === "sys" ? host.sysKey : k === "limits" ? host.limitsKey : ""])))
    property var plans: ({})
    property var stamps: ({})
    property int previous: 0
    function refresh() {
        if (!host) return;
        const next = {}, marks = {}, keys = JSON.parse(signature);
        for (const [i, side] of [-1, 1, 0].entries()) {
            const mark = JSON.stringify([mode, keys[i]]);
            marks[side] = mark;
            next[side] = stamps[side] === mark ? plans[side] : Carousel.tour(stacks[side], host.urgentKeys);
        }
        stamps = marks;
        plans = next;
    }
    function reveal(key) {
        const group = host?.stackOf(key);
        if (!group || group.front === key) return;
        chosen(group.side);
        host.engagedFront = ({});
        host.stackFronts = Object.assign({}, host.stackFronts, { [group.side]: key });
    }
    function chosen(side) {
        plans = Object.assign({}, plans, { [side]: [] });
        previous = side;
        if (running) restart();
    }
    onSignatureChanged: Qt.callLater(refresh)
    onModeChanged: Qt.callLater(refresh)
    Component.onCompleted: refresh()
    readonly property var next: host ? Carousel.turn(stacks, plans, host.urgentKeys, previous, mode) : null
    interval: mode === "changes" ? 6500 : Carousel.STACK_ROUTINE_MS
    running: available && !!next
    repeat: true
    onTriggered: {
        const move = next;
        if (!host || !available || !move) return;
        previous = move.side;
        if (mode === "changes") plans = Object.assign({}, plans, { [move.side]: plans[move.side].slice(1) });
        host.stackFronts = Object.assign({}, host.stackFronts, { [move.side]: move.key });
    }
}
