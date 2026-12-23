import QtQuick
import qs.config

Rectangle {
    id: pad
    property int fingers: 3
    property string motion: "swipe-h"
    property bool active: false
    property bool disabled: false
    property real phase: 0

    width: Theme.sp(64)
    height: Theme.sp(44)
    radius: Theme.r1
    color: active ? Theme.tint(Theme.accent, Theme.tintChip) : Theme.wash(1)
    border.width: active ? Theme.focusRingW : 1
    border.color: active ? Theme.accent : Theme.edge(2)
    opacity: disabled ? 0.45 : 1
    Behavior on color { ColorAnimation { duration: Theme.colorMs } }
    Behavior on border.color { ColorAnimation { duration: Theme.colorMs } }
    Behavior on opacity { NumberAnimation { duration: Theme.colorMs } }

    readonly property bool animate: visible && !disabled && !Theme.reduceMotion
    SequentialAnimation on phase {
        running: pad.animate
        loops: Animation.Infinite
        NumberAnimation { from: 0; to: 1; duration: Theme.shimmerMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
        PauseAnimation { duration: Theme.enterMs }
        NumberAnimation { from: 1; to: 0; duration: Theme.shimmerMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
        PauseAnimation { duration: Theme.enterMs }
    }

    Rectangle {
        anchors.centerIn: parent
        visible: pad.motion === "swipe-h"
        width: parent.width * 0.62
        height: 2
        radius: 1
        color: Theme.edge(2)
    }
    Rectangle {
        anchors.centerIn: parent
        visible: pad.motion === "swipe-v"
        width: 2
        height: parent.height * 0.56
        radius: 1
        color: Theme.edge(2)
    }
    Rectangle {
        anchors.centerIn: parent
        visible: pad.motion === "pinch"
        readonly property real ring: Math.round(Theme.sp(12) + (1 - pad.phase) * Theme.sp(16))
        width: ring
        height: ring
        radius: width / 2
        color: "transparent"
        border.width: 1
        border.color: pad.active ? Theme.accent : Theme.edge(3)
    }

    Repeater {
        model: Math.max(2, Math.min(4, pad.fingers))
        Rectangle {
            required property int index
            readonly property int count: Math.max(2, Math.min(4, pad.fingers))
            readonly property real dotSize: Math.max(4, Theme.sp(6))
            readonly property real spread: dotSize + Theme.s1 * 0.75
            readonly property real cx: pad.width / 2
            readonly property real cy: pad.height / 2
            readonly property real offset: (index - (count - 1) / 2) * spread
            readonly property real pinchAngle: (index / count) * Math.PI * 2 - Math.PI / 2
            readonly property real pinchR: Theme.sp(4) + (1 - pad.phase) * Theme.sp(9)
            readonly property real travelX: (pad.phase - 0.5) * pad.width * 0.36
            readonly property real travelY: (0.5 - pad.phase) * pad.height * 0.42
            width: dotSize
            height: dotSize
            radius: width / 2
            x: pad.motion === "pinch"
                ? Math.round(cx + Math.cos(pinchAngle) * pinchR - width / 2)
                : pad.motion === "swipe-h"
                    ? Math.round(cx + travelX + offset * 0.65 - width / 2)
                    : Math.round(cx + offset - width / 2)
            y: pad.motion === "pinch"
                ? Math.round(cy + Math.sin(pinchAngle) * pinchR - height / 2)
                : pad.motion === "swipe-v"
                    ? Math.round(cy + travelY - height / 2)
                    : Math.round(cy - height / 2)
            color: pad.active ? Theme.accent : Theme.textPrimary
        }
    }
}
