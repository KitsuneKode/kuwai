import QtQuick
import qs.config
import qs.components

Row {
    id: pm
    property var m: ({})
    property real enter: 1
    readonly property color tone: Theme.legible(m.tone || Theme.textPrimary)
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
        rise.stop();
        if (Theme.reduceMotion) {
            enter = 1;
            settled();
            return;
        }
        enter = 0;
        rise.restart();
    }
    NumberAnimation {
        id: rise
        target: pm; property: "enter"; to: 1
        duration: Theme.enterMs
        easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut
        onFinished: pm.settled()
    }

    BatteryIcon {
        anchors.verticalCenter: parent.verticalCenter
        bodyH: Theme.sp(Theme.batteryMomentH)
        pct: Number(pm.m.pct) || 0
        tone: pm.tone
        glides: false
        opacity: pm.enter
        scale: Theme.reduceMotion ? 1 : Theme.pressScale + (1 - Theme.pressScale) * pm.enter
    }
}
