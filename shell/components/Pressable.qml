import QtQuick
import qs.config

Item {
    id: press
    signal activated()
    signal keyPressed(var event)
    property bool row: false
    property bool handlePointer: true
    property bool tabStop: true
    property string label: ""
    property real cornerRadius: Theme.r2
    property int cursorShape: Qt.PointingHandCursor
    readonly property bool hovered: hover.hovered
    readonly property bool down: tap.pressed
    readonly property real downScale: row ? Theme.pressScaleRow : Theme.pressScale
    function activate() { if (enabled) activated(); }

    scale: down ? downScale : 1
    Behavior on scale { NumberAnimation { duration: press.down ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

    activeFocusOnTab: enabled && tabStop
    Keys.onPressed: e => {
        if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
            if (!e.isAutoRepeat) press.activate();
            e.accepted = true;
            return;
        }
        press.keyPressed(e);
    }
    HoverHandler { id: hover; enabled: press.handlePointer; cursorShape: press.cursorShape }
    TapHandler { id: tap; enabled: press.handlePointer; onTapped: press.activate() }
    FocusRing { cornerRadius: press.cornerRadius }

    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.focusable: true
    Accessible.onPressAction: press.activate()
}
