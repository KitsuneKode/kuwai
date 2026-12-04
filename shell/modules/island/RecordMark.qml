import QtQuick
import qs.config

Rectangle {
    id: mark

    property bool pulsing: false
    property bool paused: false
    property bool saving: false
    readonly property bool wordless: true
    readonly property bool breathing: pulsing && !paused && !saving
    readonly property real steady: saving ? Theme.recordDim : 1

    width: Theme.sp(Theme.recordDot)
    height: width
    radius: width / 2
    color: paused ? Theme.orange : Theme.red
    Behavior on color { ColorAnimation { duration: Theme.colorMs } }
    opacity: steady
    onBreathingChanged: if (!breathing) opacity = Qt.binding(() => mark.steady)

    SequentialAnimation on opacity {
        running: mark.breathing && mark.visible && !Theme.reduceMotion
        loops: Animation.Infinite
        NumberAnimation { to: 0.45; duration: Theme.breatheMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
        NumberAnimation { to: 1; duration: Theme.breatheMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
    }
}
