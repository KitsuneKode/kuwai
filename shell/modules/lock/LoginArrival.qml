import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.config
import qs.services

Scope {
    id: root

    readonly property string handoffId: String(Quickshell.env("KUWAI_HANDOFF_ID") || "").trim()
    readonly property string stampPath: handoffId !== "" ? Paths.runtime + "/kuwai/handoff-done-" + handoffId.replace(/[^A-Za-z0-9._-]/g, "_") : ""
    property bool active: false
    property real progress: 0

    Process {
        id: checkStamp
        running: root.stampPath !== "" && !Saver.locked
        command: ["sh", "-c", 'mkdir -p "$(dirname "$1")" && if [ -e "$1" ]; then exit 1; else : > "$1"; exit 0; fi', "handoff", root.stampPath]
        onExited: code => {
            if (code === 0) {
                root.active = true;
                holdTimer.restart();
            }
        }
    }

    Timer {
        id: holdTimer
        interval: Theme.reduceMotion ? Theme.enterMs : Theme.unlockLeadMs * 2
        onTriggered: revealAnim.restart()
    }

    NumberAnimation {
        id: revealAnim
        target: root
        property: "progress"
        from: 0
        to: 1
        duration: Theme.reduceMotion ? Theme.enterMs : Theme.unlockMs + Theme.unlockLeadMs
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Theme.easeDrawer
        onFinished: root.active = false
    }

    Variants {
        model: Quickshell.screens
        LazyLoader {
            id: slot
            required property ShellScreen modelData
            active: root.active
            PanelWindow {
                screen: slot.modelData
                anchors { top: true; bottom: true; left: true; right: true }
                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.namespace: "kuwai.unlock"
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                mask: Region {}
                color: "transparent"

                Item {
                    id: stage
                    anchors.fill: parent
                    opacity: Theme.reduceMotion ? (1 - root.progress) : 1
                    layer.enabled: !Theme.reduceMotion && root.progress > 0.001
                    layer.smooth: true
                    layer.effect: ShaderEffect {
                        property color accent: Theme.accent
                        property vector2d size: Qt.vector2d(stage.width, stage.height)
                        property vector2d center: Qt.vector2d(stage.width / 2, stage.height / 2)
                        property real mode: 1
                        property real t: 1 - root.progress
                        property real radius: 0
                        fragmentShader: Qt.resolvedUrl("../../shaders/portal.frag.qsb")
                    }

                    Rectangle { anchors.fill: parent; color: Theme.desktop }
                    Image {
                        id: wall
                        anchors.fill: parent
                        source: (Hyde.lockWallpaper || Hyde.wallpaper) ? "file://" + (Hyde.lockWallpaper || Hyde.wallpaper) : ""
                        sourceSize: Qt.size(640, 360)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: false
                        cache: false
                        visible: false
                    }
                    MultiEffect {
                        anchors.fill: parent
                        visible: wall.status === Image.Ready
                        source: wall
                        blurEnabled: true
                        blur: 1
                        blurMax: 48
                        saturation: 0.55
                    }
                    Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.22) }
                    LoginWelcome {
                        anchors.centerIn: parent
                        name: Account.name || Quickshell.env("USER") || ""
                        progress: 1 - root.progress
                        motion: Theme.reduceMotion ? 0 : 1
                    }
                }
            }
        }
    }
}
