import QtQuick
import qs.config

Rectangle {
    id: mark

    property bool pulsing: false
    readonly property bool wordless: true

    width: Theme.sp(Theme.recordDot)
    height: width
    radius: width / 2
    color: Theme.red
    opacity: 1
    onPulsingChanged: if (!pulsing) opacity = 1

    SequentialAnimation on opacity {
        running: mark.pulsing && mark.visible && !Theme.reduceMotion
        loops: Animation.Infinite
        NumberAnimation { to: 0.45; duration: Theme.breatheMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
        NumberAnimation { to: 1; duration: Theme.breatheMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
    }
}
