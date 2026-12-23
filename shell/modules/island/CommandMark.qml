import QtQuick
import qs.config
import qs.components

Item {
    id: cm
    property var m: ({})
    property real enter: 1
    property real bump: 0
    readonly property real bumpScale: 1.02
    signal settled()

    implicitWidth: glyph.width
    implicitHeight: glyph.height
    Accessible.ignored: true

    property real lastAt: 0
    property int lastCount: 0
    onMChanged: {
        if (m.kind !== "command" || !m.at || m.at === lastAt) return;
        const again = lastAt !== 0 && m.count > lastCount && m.count > 1;
        lastAt = m.at;
        lastCount = m.count || 0;
        if (again) pulse();
        else play();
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
    function pulse() {
        if (Theme.reduceMotion) return;
        swell.restart();
    }
    NumberAnimation {
        id: rise
        target: cm; property: "enter"; to: 1
        duration: Theme.enterMs
        easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut
        onFinished: cm.settled()
    }
    SequentialAnimation {
        id: swell
        NumberAnimation { target: cm; property: "bump"; to: 1; duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        NumberAnimation { target: cm; property: "bump"; to: 0; duration: Theme.bumpBackMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    }

    Icon {
        id: glyph
        anchors.centerIn: parent
        name: cm.m.glyph || "check-circle"
        style: "fill"
        size: Theme.glyphM
        color: Theme.legible(cm.m.tone || Theme.green)
        opacity: cm.enter
        scale: Theme.reduceMotion ? 1 : (Theme.pressScale + (1 - Theme.pressScale) * cm.enter) * (1 + (cm.bumpScale - 1) * cm.bump)
    }
}
