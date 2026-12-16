import QtQuick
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
    property int decoding: 0
    property bool held: false
    property bool capped: false
    onDecodingChanged: reveal()
    function reveal() {
        if (!held || revealAnim.running || progress > 0) return;
        if (decoding > 0 && !capped) return;
        decodeCap.stop();
        revealAnim.restart();
    }

    Process {
        id: checkStamp
        running: root.stampPath !== ""
        command: ["sh", "-c", 'mkdir -p "$(dirname "$1")" && if [ -e "$1" ]; then exit 1; else : > "$1"; exit 0; fi', "handoff", root.stampPath]
        onExited: code => {
            if (code === 0 && !Saver.locked) {
                root.active = true;
                root.held = false;
                root.capped = false;
                holdTimer.restart();
                decodeCap.restart();
            }
        }
    }

    Timer {
        id: holdTimer
        interval: Theme.reduceMotion ? Theme.enterMs : Theme.unlockLeadMs * 2
        onTriggered: { root.held = true; root.reveal(); }
    }

    Timer {
        id: decodeCap
        interval: Theme.lockEnterMs
        onTriggered: { root.capped = true; root.reveal(); }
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
                        property real t: root.progress
                        property real radius: 0
                        property real invert: 1
                        property vector4d crop: Qt.vector4d(0, 0, 1, 1)
                        fragmentShader: Qt.resolvedUrl("../../shaders/portal.frag.qsb")
                    }

                    Rectangle { anchors.fill: parent; color: Theme.desktop }
                    Image {
                        id: wall
                        anchors.fill: parent
                        readonly property string path: Hyde.wallpaperFor(slot.modelData ? slot.modelData.name : "")
                        source: path ? "file://" + path : ""
                        sourceSize: Qt.size(Theme.screenSize(slot.modelData, "width", 1920), Theme.screenSize(slot.modelData, "height", 1080))
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        readonly property bool busy: status === Image.Loading
                        property bool counted: false
                        function count(on) {
                            if (on === counted) return;
                            counted = on;
                            root.decoding += on ? 1 : -1;
                        }
                        onBusyChanged: count(busy)
                        Component.onCompleted: count(busy)
                        Component.onDestruction: count(false)
                    }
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
