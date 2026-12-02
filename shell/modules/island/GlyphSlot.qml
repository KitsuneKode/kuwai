import QtQuick
import QtQuick.Effects
import qs.config
import qs.components

Item {
    id: slot
    property real size: Theme.s4
    property string name: ""
    property color tone: Theme.textSecondary
    property bool bold: true
    property bool gone: false
    property bool on: false
    property real k: on ? 1 : 0
    function settle() { glide.enabled = false; k = Qt.binding(() => slot.on ? 1 : 0); glide.enabled = true; }
    Behavior on k { id: glide; NumberAnimation { duration: slot.on ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    anchors.fill: parent
    opacity: k
    visible: k > 0.01
    scale: Theme.reduceMotion ? 1 : 0.25 + 0.75 * k
    layer.enabled: !Theme.reduceMotion && k > 0.01 && k < 0.99
    layer.smooth: true
    layer.effect: MultiEffect { blurEnabled: true; blurMax: Theme.s1; blur: 1 - slot.k; autoPaddingEnabled: true }
    Icon {
        anchors.centerIn: parent
        name: slot.name
        size: slot.size
        color: slot.tone
        style: slot.bold ? "bold" : "regular"
    }
}
