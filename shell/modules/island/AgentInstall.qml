import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services

SettingsGroup {
    id: kit
    property bool open: false
    property string asking: ""
    readonly property var agents: AgentPrefs.missing
    readonly property string names: {
        const some = agents.slice(0, 3).map(a => a.name);
        return agents.length > 3 ? some.join(", ") + " and " + (agents.length - 3) + " more" : some.length === 2 ? some.join(" and ") : some.join(", ");
    }
    visible: agents.length > 0
    function flip() { open = !open; asking = ""; }
    function ask(id) { asking = id; }
    function start(agent) {
        asking = "";
        Island.close();
        Apps.run([Paths.bin + "/kuwai-term", "--title", "Install " + agent.name, "--", Paths.bin + "/kuwai-agent-install", agent.id, "--yes", "--hold"]);
    }

    SettingsRow {
        label: "Agents you don’t have"
        detail: kit.names
        ActionPill {
            text: kit.open ? "Hide" : "Show"
            Accessible.name: (kit.open ? "Hide" : "Show") + " the agents you don’t have"
            onClicked: kit.flip()
        }
    }
    Repeater {
        model: kit.open ? kit.agents.length : 0
        delegate: SettingsRow {
            id: entry
            required property int index
            readonly property var agent: kit.agents[index] || ({ id: "", name: "", command: "", needs: "" })
            readonly property bool asked: kit.asking !== "" && kit.asking === agent.id
            first: false
            label: asked ? "Install " + agent.name + "?" : agent.name
            detail: asked ? agent.command : agent.needs ? "Needs " + agent.needs + " first" : ""
            lead: Component { AgentMark { agent: entry.agent.id; name: entry.agent.name } }
            onAskedChanged: if (asked) Qt.callLater(() => no.forceActiveFocus(Qt.TabFocusReason))
            ActionPill {
                visible: !entry.asked && !entry.agent.needs
                text: "Install…"
                Accessible.name: "Install " + entry.agent.name
                Accessible.description: "Shows the command first"
                onClicked: kit.ask(entry.agent.id)
            }
            ActionPill {
                id: no
                visible: entry.asked
                text: "Cancel"
                Accessible.name: "Don’t install " + entry.agent.name
                onClicked: kit.ask("")
            }
            ActionPill {
                visible: entry.asked
                text: "Run"
                tone: "go"
                Accessible.name: "Run the installer of " + entry.agent.name + " in a terminal"
                Accessible.description: entry.agent.command
                onClicked: kit.start(entry.agent)
            }
        }
    }
}
