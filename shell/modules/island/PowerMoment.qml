import QtQuick
import qs.config
import qs.components

Row {
    id: pm
    property var m: ({})
    property real enter: 1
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

    Label {
        anchors.verticalCenter: parent.verticalCenter
        text: (Number(pm.m.pct) || 0) + "%"
        size: Theme.tBody; weight: Theme.wSemibold; rounded: true
        tabular: true
        color: pm.tone
        opacity: pm.enter
    }
    Item {
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.sp(Theme.glyphM); height: width
        Icon {
            anchors.centerIn: parent
            name: pm.m.mark || ""
            size: parent.width
            color: pm.tone
            opacity: pm.enter
            scale: Theme.reduceMotion ? 1 : Theme.pressScale + (1 - Theme.pressScale) * pm.enter
        }
    }
}
