import QtQuick
import qs.config

Item {
    id: bar

    property real value: 0
    property color tone: Theme.accent
    property color track: Theme.wash(2)
    property int cells: 10
    property real gap: 2
    property int delay: 0
    property real shown: Theme.reduceMotion ? value : 0
    readonly property real cellW: (width - (cells - 1) * gap) / cells
    implicitHeight: 4
    Component.onCompleted: if (!Theme.reduceMotion) fill.start()
    onValueChanged: if (!fill.running) shown = value

    SequentialAnimation {
        id: fill
        PauseAnimation { duration: bar.delay }
        NumberAnimation { target: bar; property: "shown"; to: bar.value; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    }

    Repeater {
        model: bar.cells
        Rectangle {
            required property int index
            x: Math.round(index * (bar.cellW + bar.gap))
            width: Math.max(1, Math.round(bar.cellW))
            height: bar.height
            radius: height / 2
            color: bar.track
            Rectangle {
                readonly property real part: Math.max(0, Math.min(1, bar.shown * bar.cells - parent.index))
                visible: part > 0
                width: Math.max(parent.height, parent.width * part)
                height: parent.height
                radius: parent.radius
                color: bar.tone
            }
        }
    }
}
