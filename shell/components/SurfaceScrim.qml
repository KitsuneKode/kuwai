import QtQuick
import qs.config

Item {
    id: scrim
    property string shape: "rect"
    property real cornerRadius: Theme.r4
    property int holds: 0
    readonly property bool isScrim: true
    function hold(on) { holds = Math.max(0, holds + (on ? 1 : -1)); }
    anchors.fill: parent
    z: 1000
    opacity: holds > 0 ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity {
        NumberAnimation { duration: scrim.holds > 0 ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    }
    Loader {
        anchors.fill: parent
        active: scrim.visible
        sourceComponent: scrim.shape === "notch" ? notchDim : scrim.shape === "glass" ? glassDim : rectDim
    }
    Component {
        id: notchDim
        NotchShape {
            w: scrim.width
            h: scrim.height
            ear: 0
            radius: scrim.cornerRadius
            fill: Theme.scrim(0.5)
            expand: 0
            drawStroke: false
        }
    }
    Component {
        id: glassDim
        GlassCard {
            radius: scrim.cornerRadius
            tint: Theme.scrim(0.5)
            rimColor: "transparent"
            sheen: 0
            darkRing: 0
        }
    }
    Component {
        id: rectDim
        Rectangle {
            radius: scrim.cornerRadius
            color: Theme.scrim(0.5)
        }
    }
}
