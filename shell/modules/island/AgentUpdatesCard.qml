import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services

Card {
    id: ag
    property bool all: false
    readonly property var agents: Updates.agents
    readonly property int count: agents.available.length
    readonly property var list: all ? agents.rows : agents.rows.filter(r => r.canUpdate || r.reached === false || (r.note && r.source !== "Arch"))
    visible: agents.rows.length > 0 || agents.trouble !== ""
    Accessible.role: Accessible.Grouping
    Accessible.name: "Coding agents"

    Item {
        width: parent.width
        height: Math.max(Theme.sp(34), agHead.implicitHeight, toggle.visible ? toggle.height : 0)
        Icon { id: agIcon; anchors.verticalCenter: parent.verticalCenter; name: "robot"; size: Theme.sp(Theme.glyphM); color: Theme.accent }
        Column {
            id: agHead
            x: Math.max(Theme.s5 + Theme.s2, agIcon.width + Theme.s3)
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - x - (toggle.visible ? toggle.width + Theme.s3 : 0)
            spacing: 1
            Label {
                width: parent.width
                wrapMode: Text.Wrap
                text: ag.count ? "Coding agents · " + ag.count + (ag.count === 1 ? " update" : " updates") : "Coding agents"
                size: Theme.tCallout
                weight: Theme.wSemibold
            }
            Label {
                width: parent.width
                wrapMode: Text.Wrap
                text: ag.agents.trouble || (ag.agents.offline ? "Connect to the internet to update agents." : ag.agents.unreachable ? "Release pages unavailable. Showing saved versions until the next daily check."
                    : ag.count ? "Update each agent separately after closing it" : "No separate updates found")
                size: Theme.tFootnote
                color: ag.agents.trouble || ag.agents.offline || ag.agents.unreachable ? Theme.orange : Theme.textTertiary
            }
        }
        Button {
            id: toggle
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            visible: ag.agents.rows.length > 0
            kind: "quiet"
            text: ag.all ? "Show fewer" : "All versions"
            icon: ag.all ? "caret-up" : "caret-down"
            onClicked: ag.all = !ag.all
        }
    }

    Repeater {
        model: ag.list
        Item {
            id: agentRow
            required property var modelData
            required property int index
            readonly property bool busy: Updates.agents.inUse(modelData)
            readonly property bool applying: Updates.agents.applying === modelData.id
            readonly property string detail: [modelData.ready ? "" : modelData.current || "Version unknown",
                modelData.ready || modelData.latest ? "" : "latest unavailable", modelData.source,
                modelData.canUpdate && busy ? "Close it, then check again" : "",
                modelData.reached === false && !ag.agents.unreachable ? "Release page unavailable. Showing the saved version." : "", modelData.note].filter(Boolean).join(" · ")
            width: parent.width
            height: Math.max(Theme.sp(44), agWords.implicitHeight + Theme.s2)
            Accessible.role: Accessible.ListItem
            Accessible.name: agentRow.modelData.name + (agentRow.modelData.ready ? ", " + agentRow.modelData.current + " to " + agentRow.modelData.latest : "") + ", " + agentRow.detail
            Rectangle { visible: agentRow.index > 0; width: parent.width; height: 1; color: Theme.cardEdge }
            AgentMark {
                id: agMark
                anchors.verticalCenter: parent.verticalCenter
                agent: agentRow.modelData.id
                name: agentRow.modelData.name
            }
            Column {
                id: agWords
                x: agMark.width + Theme.s3
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - x - (updateAgent.visible ? updateAgent.width + Theme.s3 : 0)
                spacing: 1
                Label {
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: agentRow.modelData.name
                    size: Theme.tBody
                    weight: Theme.wMedium
                }
                UpdateVersion {
                    visible: agentRow.modelData.ready
                    width: parent.width
                    from: agentRow.modelData.current
                    to: agentRow.modelData.latest
                }
                Label {
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: agentRow.detail
                    size: Theme.tFootnote
                    color: Theme.textTertiary
                }
            }
            Button {
                id: updateAgent
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                agentHidden: true
                visible: agentRow.modelData.canUpdate
                busy: agentRow.applying
                enabled: !ag.agents.offline && agentRow.modelData.reached !== false && !agentRow.busy && !Updates.agents.busy && !Updates.running
                text: agentRow.applying ? "Updating…" : "Update"
                label: "Update " + agentRow.modelData.name
                onClicked: Updates.agents.check(agentRow.modelData)
            }
        }
    }
}
