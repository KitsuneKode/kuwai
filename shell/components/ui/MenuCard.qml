import QtQuick
import qs.config
import qs.components

Item {
    id: card
    property bool shown: false
    property string title: ""
    property bool within: true
    property real originX: 0
    property real originY: 0
    readonly property bool floats: true
    readonly property real pad: Theme.s1
    property real k: 0
    readonly property real grow: Theme.reduceMotion ? 1 : 0.96 + 0.04 * k
    signal gone()

    opacity: k
    transform: Scale { origin.x: card.originX; origin.y: card.originY; xScale: card.grow; yScale: card.grow }
    Behavior on k { NumberAnimation { duration: card.shown ? Theme.menuInMs : Theme.menuOutMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    onShownChanged: k = shown ? 1 : 0
    Component.onCompleted: if (shown) k = 1
    onKChanged: if (!shown && k === 0) gone()

    Accessible.role: Accessible.PopupMenu
    Accessible.name: title || "Menu"

    MenuSurface { anchors.fill: parent; within: card.within }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: m => m.accepted = true; Accessible.ignored: true }
}
