import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.services

Scope {
    id: fade

    property bool fading: false
    property real level: 0
    readonly property real most: 0.85
    NumberAnimation { id: fadeIn; target: fade; property: "level"; to: fade.most; duration: Theme.idleDimMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeIn }
    NumberAnimation { id: fadeOut; target: fade; property: "level"; to: 0; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    onFadingChanged: { if (fading) { fadeOut.stop(); fadeIn.restart(); } else { fadeIn.stop(); fadeOut.restart(); } }

    Variants {
        model: Quickshell.screens
        LazyLoader {
            id: slot
            required property ShellScreen modelData
            active: fade.fading || fade.level > 0
            PanelWindow {
                id: fadeWindow
                screen: slot.modelData
                anchors { top: true; bottom: true; left: true; right: true }
                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.namespace: "kuwai.fade"
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                mask: Region {}
                color: "transparent"
                readonly property real shade: fade.level
                Rectangle {
                    anchors.fill: parent
                    color: "black"
                    opacity: fade.level
                }
            }
        }
    }
}
