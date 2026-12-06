import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services

Item {
    id: sv
    property real maxHeight: 400
    property var info: null
    implicitWidth: parent ? parent.width : Theme.panelM
    implicitHeight: Math.min(maxHeight, col.implicitHeight)
    height: implicitHeight

    function badgeTone(ok) { return ok ? Theme.green : Theme.orange; }

    Process {
        id: probe
        command: [Paths.bin + "/kuwai-sec-info"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { sv.info = JSON.parse(text); } catch (e) {}
            }
        }
    }
    Timer {
        interval: Theme.panelPollMs
        repeat: true
        running: sv.visible
        triggeredOnStart: true
        onTriggered: if (!probe.running) probe.running = true
    }

    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: col.implicitHeight
        clip: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
            id: col
            width: flick.width
            spacing: Theme.s3

            Ui.Card {
                spacing: Theme.s2
                Label {
                    text: "System posture"
                    size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary
                }
                Grid {
                    width: parent.width
                    columns: 2
                    columnSpacing: Theme.s3
                    rowSpacing: Theme.s2
                    readonly property real cellW: (width - columnSpacing) / 2
                    Repeater {
                        model: sv.info ? [
                            { label: "Firewall", value: sv.info.firewallActive ? sv.info.firewall.toUpperCase() : "Off", ok: sv.info.firewallActive },
                            { label: "Polkit auth", value: sv.info.polkitActive ? "Active" : "Inactive", ok: sv.info.polkitActive },
                            { label: "Containers", value: sv.info.podmanRootless ? "Rootless Podman" : sv.info.dockerActive ? "Rootful Docker" : "None", ok: sv.info.podmanRootless },
                            { label: "Kernel", value: sv.info.kernel && sv.info.kernel.needsReboot ? "Reboot pending" : "Up to date", ok: !(sv.info.kernel && sv.info.kernel.needsReboot) }
                        ] : []
                        Rectangle {
                            required property var modelData
                            width: parent.cellW
                            height: Theme.sp(42)
                            radius: Theme.r2
                            color: Theme.wash(1)
                            border.width: 1
                            border.color: Theme.edge(0)
                            Row {
                                anchors { fill: parent; leftMargin: Theme.s3; rightMargin: Theme.s3 }
                                spacing: Theme.s2
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Theme.s2; height: Theme.s2; radius: width / 2
                                    color: sv.badgeTone(modelData.ok)
                                }
                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    Label { text: modelData.label; size: Theme.tCaption; color: Theme.textTertiary }
                                    Label { text: modelData.value; size: Theme.tSub; weight: Theme.wSemibold; color: Theme.textPrimary }
                                }
                            }
                        }
                    }
                }
            }

            Ui.Card {
                spacing: Theme.s2
                visible: !!sv.info
                Item {
                    width: parent.width
                    height: Theme.sp(20)
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Keys & indexed secrets"
                        size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary
                    }
                    Ui.Button {
                        visible: !!(sv.info && sv.info.secretShots > 0)
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        height: Theme.sp(24); size: Theme.tFootnote
                        kind: "quiet"
                        text: "Review screenshots"
                        onClicked: { Island.close(); Clipboard.toggle("shots"); }
                    }
                }
                Row {
                    width: parent.width
                    spacing: Theme.s4
                    Label {
                        text: "SSH keys loaded: " + (sv.info ? sv.info.sshKeys : 0)
                        size: Theme.tSub; tabular: true; color: Theme.textSecondary
                    }
                    Label {
                        text: "Secret screenshots: " + (sv.info ? sv.info.secretShots : 0)
                        size: Theme.tSub; tabular: true
                        color: sv.info && sv.info.secretShots > 0 ? Theme.orange : Theme.green
                    }
                }
            }

            Ui.Card {
                spacing: Theme.s2
                visible: !!sv.info
                Label {
                    text: sv.info && sv.info.exposedPorts && sv.info.exposedPorts.length
                        ? "Network listeners (" + sv.info.exposedPorts.length + ")"
                        : "Network listeners"
                    size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.textTertiary
                }
                Label {
                    visible: !(sv.info && sv.info.exposedPorts && sv.info.exposedPorts.length)
                    text: "No ports exposed beyond localhost"
                    size: Theme.tSub; color: Theme.green
                }
                Flow {
                    visible: !!(sv.info && sv.info.exposedPorts && sv.info.exposedPorts.length)
                    width: parent.width
                    spacing: Theme.s2
                    Repeater {
                        model: sv.info && sv.info.exposedPorts ? sv.info.exposedPorts : []
                        Rectangle {
                            required property var modelData
                            height: Theme.sp(24); radius: Theme.r1
                            width: portLbl.implicitWidth + Theme.s3
                            color: Qt.alpha(Theme.orange, Theme.tintNotice)
                            Label {
                                id: portLbl
                                anchors.centerIn: parent
                                text: modelData.proc + " :" + modelData.port
                                size: Theme.tFootnote; weight: Theme.wMedium; tabular: true; color: Theme.orange
                            }
                        }
                    }
                }
            }

            Ui.Card {
                spacing: Theme.s1
                visible: !!(sv.info && sv.info.tips && sv.info.tips.length)
                Label {
                    text: "Attention"
                    size: Theme.tFootnote; weight: Theme.wMedium; color: Theme.orange
                }
                Repeater {
                    model: sv.info && sv.info.tips ? sv.info.tips : []
                    Label {
                        required property string modelData
                        width: parent.width; wrapMode: Text.WordWrap
                        text: "• " + modelData
                        size: Theme.tSub; color: Theme.textSecondary
                    }
                }
            }
        }
    }
    ScrollFade { flickable: flick }
    ScrollHint { flickable: flick; inside: true }
}
