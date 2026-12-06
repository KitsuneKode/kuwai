import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.config

ShellRoot {
    id: root
    property real coverOpacity: 1

    NumberAnimation {
        id: reveal
        target: root
        property: "coverOpacity"
        to: 0
        duration: Theme.reduceMotion ? 0 : Theme.enterMs
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Theme.easeOut
        onFinished: Qt.quit()
    }

    Variants {
        id: covers
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            readonly property bool captured: still.hasContent
            screen: modelData
            color: "transparent"
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            mask: Region {}
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            WlrLayershell.namespace: "kuwai.restart-cover"

            ScreencopyView {
                id: still
                anchors.fill: parent
                captureSource: modelData
                paintCursor: false
                opacity: root.coverOpacity
            }
        }
    }

    SocketServer {
        active: covers.instances.length > 0 && covers.instances.every(c => c.captured)
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "") + "/kuwai/restart-cover.sock"
        handler: Socket {
            parser: SplitParser {
                onRead: reveal.start()
            }
        }
    }

    Timer {
        running: true
        interval: Theme.settleMs * 10
        onTriggered: reveal.start()
    }
}
