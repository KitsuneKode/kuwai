import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services

Column {
    id: page
    spacing: 18
    readonly property var agents: AgentPrefs.rows(Providers.every, Limits.providers)
    readonly property int shownN: page.agents.filter(r => r.on).length
    Component.onCompleted: { AgentPrefs.look(); Providers.refresh(false); }

    SettingsGroup {
        SettingsRow {
            key: "agentsHidden"
            label: "Agents shown"
            detail: "Turn one off and kuwai stops showing it, checking its limits and alerting for it. It stays signed in and on in T3 Code, and it still appears when it’s waiting for your answer."
            Label {
                visible: page.agents.length > 0
                text: page.shownN + " of " + page.agents.length
                size: Theme.tSub; color: Theme.textSecondary; tabular: true
            }
        }
    }
    SettingsGroup {
        visible: page.agents.length > 0
        Repeater {
            model: page.agents.length
            delegate: Column {
                id: entry
                required property int index
                readonly property var agent: page.agents[index] || ({ id: "", name: "", on: false, accounts: [] })
                width: parent ? parent.width : 0
                SettingsRow {
                    first: entry.index === 0
                    label: entry.agent.name
                    detail: !entry.agent.on ? "Off" : entry.agent.accounts.length ? entry.agent.accounts.length + " accounts" : ""
                    lead: Component { AgentMark { agent: entry.agent.id; name: entry.agent.name } }
                    Toggle { label: entry.agent.name; on: entry.agent.on; onToggled: AgentPrefs.set(entry.agent.id, !entry.agent.on) }
                }
                Repeater {
                    model: entry.agent.on ? entry.agent.accounts.length : 0
                    delegate: SettingsRow {
                        id: sub
                        required property int index
                        readonly property var account: entry.agent.accounts[index] || ({ ref: "", name: "", on: false, direct: false })
                        first: false
                        label: account.name
                        detail: !account.on ? "Off" : account.direct ? "Usage limits" : ""
                        lead: Component { Item { width: Theme.sp(Theme.s5); height: 1 } }
                        Toggle { label: sub.account.name; on: sub.account.on; onToggled: AgentPrefs.set(sub.account.ref, !sub.account.on) }
                    }
                }
            }
        }
    }
    EmptyState {
        visible: AgentPrefs.looked && page.agents.length === 0
        width: page.width
        icon: "code"
        title: "No coding agents"
        body: "Install one and it appears here."
    }
}
