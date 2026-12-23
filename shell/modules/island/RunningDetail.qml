import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/running.mjs" as R

Item {
    id: detail
    required property var info
    required property string key
    required property Item panel
    readonly property real textX: Theme.rowInset + panel.markW + Theme.rowGap
    readonly property var listed: R.portsShown(info ? info.ports : [])
    readonly property var kids: info ? info.children : []
    readonly property int unseen: info ? info.procs - kids.length : 0
    height: col.implicitHeight + Theme.s3
    Accessible.role: Accessible.Grouping
    Accessible.name: "Details"

    Column {
        id: col
        x: detail.textX
        width: parent.width - x - Theme.rowInset
        spacing: Theme.s1
        Label {
            visible: !!detail.info && detail.info.guard === "no"
            width: parent.width
            text: detail.info ? R.lockReason(detail.info) : ""
            wrapMode: Text.Wrap
            size: Theme.tFootnote; color: Theme.textSecondary
        }
        Label {
            visible: text !== ""
            width: parent.width
            text: detail.info ? R.facts(detail.info, detail.panel.mode).join(" · ") : ""
            wrapMode: Text.Wrap
            size: Theme.tFootnote; color: Theme.textTertiary; tabular: true
        }
        Repeater {
            model: ScriptModel { values: detail.listed.shown; objectProp: "port" }
            Item {
                id: line
                required property var modelData
                readonly property var port: detail.listed.shown.find(p => p.port === modelData.port) || modelData
                readonly property bool wide: port.reach !== "here"
                width: col.width
                height: Theme.sp(30)
                Accessible.role: Accessible.ListItem
                Accessible.name: "Port " + port.port + ", " + R.reachText(port)
                Label {
                    id: number
                    anchors.verticalCenter: parent.verticalCenter
                    width: detail.panel.portW
                    text: ":" + line.port.port
                    size: Theme.tSub; weight: Theme.wMedium; tabular: true
                }
                Label {
                    anchors { left: number.right; right: acts.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                    text: detail.panel.stacked ? R.reachText(line.port) : line.port.reach === "all" ? "Whole network: other devices can connect" : line.wide ? "Other devices can connect at " + line.port.host : "Only this computer"
                    elide: Text.ElideRight
                    size: Theme.tFootnote; color: line.wide ? Theme.orange : Theme.textTertiary
                }
                Row {
                    id: acts
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: Theme.s1
                    Ui.Button {
                        readonly property bool runningStep: true
                        height: Theme.sp(26); size: Theme.tFootnote; kind: "quiet"
                        text: "Open"
                        label: "Open port " + line.port.port + " in the browser"
                        onClicked: Running.openPort(line.port)
                    }
                    Ui.Button {
                        readonly property bool runningStep: true
                        height: Theme.sp(26); size: Theme.tFootnote; kind: "quiet"
                        text: "Copy"
                        label: "Copy the address " + R.address(line.port)
                        onClicked: Running.copyPort(line.port)
                    }
                }
            }
        }
        Label {
            visible: detail.listed.more > 0
            width: parent.width
            text: "and " + R.count(detail.listed.more, "port", "ports") + " it opened for itself, only for this computer"
            elide: Text.ElideRight
            size: Theme.tFootnote; color: Theme.textTertiary
        }
        Repeater {
            model: ScriptModel { values: detail.kids; objectProp: "pid" }
            RunningChild {
                required property var modelData
                width: col.width
                info: detail.kids.find(c => c.pid === modelData.pid) || modelData
                rowKey: detail.key
                asked: !!detail.info && detail.info.guard === "ask"
                locked: !detail.info || detail.info.guard === "no"
                panel: detail.panel
            }
        }
        Label {
            visible: detail.unseen > 0
            width: parent.width
            text: "and " + detail.unseen + " more"
            size: Theme.tFootnote; color: Theme.textTertiary; tabular: true
        }
    }
}
