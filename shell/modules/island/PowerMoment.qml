import QtQuick
import qs.config
import qs.components

Row {
    id: pm
    property var m: ({})
    property real shownPct: Number(m.pct) || 0
    property real enter: 1
    readonly property bool charging: m.kind === "power" && m.plug === "in" && m.mark === "battery-charging"
    readonly property color tone: m.tone || Theme.textPrimary
    signal settled()

    spacing: Theme.s1
    Accessible.ignored: true

    property real lastAt: 0
    onMChanged: {
        if (m.kind !== "power" || !m.at || m.at === lastAt) return;
        lastAt = m.at;
        play();
    }
    function play() {
        fill.stop(); rise.stop(); ping.stop();
        if (Theme.reduceMotion) {
            shownPct = Number(m.pct) || 0;
            enter = 1;
            settled();
            return;
        }
        shownPct = charging ? 0 : Number(m.pct) || 0;
        enter = 0;
        rise.restart();
        if (charging) { fill.restart(); ping.restart(); }
        else settleLater.restart();
    }
    NumberAnimation {
        id: rise
        target: pm; property: "enter"; to: 1
        duration: Theme.enterMs
        easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut
    }
    NumberAnimation {
        id: fill
        target: pm; property: "shownPct"; from: 0; to: Number(pm.m.pct) || 0
        duration: Theme.chargeFillMs
        easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut
        onFinished: pm.settled()
    }
    Timer { id: settleLater; interval: Theme.enterMs; onTriggered: pm.settled() }

    Label {
        anchors.verticalCenter: parent.verticalCenter
        text: Math.round(pm.shownPct) + "%"
        size: Theme.tBody; weight: Theme.wSemibold; rounded: true
        tabular: true
        color: pm.tone
        opacity: pm.enter
    }
    Item {
        id: mark
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.sp(Theme.glyphM); height: width
        Icon {
            id: markIcon
            anchors.centerIn: parent
            name: pm.m.mark || ""
            size: parent.width
            color: pm.tone
            opacity: pm.enter
            scale: Theme.reduceMotion ? 1 : Theme.pressScale + (1 - Theme.pressScale) * pm.enter
        }
        Rectangle {
            id: ring
            anchors.centerIn: parent
            width: parent.width + Theme.s1
            height: Math.round(parent.height * 0.6) + Theme.s1
            radius: height / 2
            color: "transparent"
            border.width: 1.5
            border.color: pm.tone
            opacity: 0
            visible: opacity > 0.001
        }
        SequentialAnimation {
            id: ping
            PauseAnimation { duration: Theme.chargeRingDelayMs }
            ParallelAnimation {
                NumberAnimation { target: ring; property: "scale"; from: 1; to: 1.6; duration: Theme.breatheMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                NumberAnimation { target: ring; property: "opacity"; from: 0.9; to: 0; duration: Theme.breatheMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
            }
        }
    }
}
