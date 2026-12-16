import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.config
import qs.services

Scope {
    id: root

    Variants {
        model: Quickshell.screens

        Scope {
            id: one
            required property ShellScreen modelData
            readonly property var monitor: Hyprland.monitorFor(modelData)
            readonly property bool film: !!monitor && !!monitor.activeWorkspace && monitor.activeWorkspace.hasFullscreen
            readonly property bool mic: Activities.micInUse
            readonly property bool cam: Activities.camInUse
            readonly property bool wanted: (mic || cam) && film && !Saver.locked && !Saver.showing && !Saver.screensOff

            LazyLoader {
                active: one.wanted
                PanelWindow {
                    screen: one.modelData
                    anchors.top: true
                    anchors.right: true
                    margins.top: Theme.s2
                    margins.right: Theme.s2
                    implicitWidth: dots.implicitWidth + Theme.s2
                    implicitHeight: Theme.s4
                    exclusiveZone: 0
                    color: "transparent"
                    WlrLayershell.namespace: "kuwai.privacy"
                    WlrLayershell.layer: WlrLayer.Overlay
                    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                    mask: Region {}
                    Row {
                        id: dots
                        anchors.centerIn: parent
                        spacing: Theme.s1
                        Rectangle {
                            visible: one.cam
                            width: Theme.s2; height: width; radius: width / 2
                            color: Theme.green
                            Accessible.role: Accessible.Indicator
                            Accessible.name: "Camera in use" + (Activities.camUsers.length ? " · " + Activities.camUsers.join(", ") : "")
                        }
                        Rectangle {
                            visible: one.mic
                            width: Theme.s2; height: width; radius: width / 2
                            color: Theme.orange
                            Accessible.role: Accessible.Indicator
                            Accessible.name: Meeting.active ? (Meeting.paused ? "Microphone held by a paused meeting" : "Microphone in use by a meeting recording")
                                : "Microphone in use" + (Activities.micUseSummary ? " · " + Activities.micUseSummary : "")
                        }
                    }
                }
            }
        }
    }
}
