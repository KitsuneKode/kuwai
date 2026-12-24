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
    Component.onCompleted: { AgentPrefs.look(); AgentPrefs.lookFurther(); Providers.refresh(false); AgentAnswers.refresh(); }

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
    SettingsGroup {
        visible: AgentAnswers.ready
        title: "Answer from the island"
        SettingsRow {
            label: "Allow and Deny"
            detail: AgentAnswers.trouble || "For agents in any terminal. Turning one on adds kuwai to that agent’s own settings. Turning it off leaves it only saying what it’s doing."
        }
        Repeater {
            model: AgentAnswers.agents.length
            delegate: SettingsRow {
                id: answers
                required property int index
                readonly property var agent: AgentAnswers.agents[index] || ({ id: "", name: "", canAnswer: false, answers: false, about: "", noAnswer: "" })
                first: false
                label: agent.name
                detail: agent.canAnswer ? agent.about : agent.noAnswer
                lead: Component { AgentMark { agent: answers.agent.id; name: answers.agent.name } }
                Toggle {
                    visible: answers.agent.canAnswer
                    label: "Answer " + answers.agent.name + " from the island"
                    on: answers.agent.answers
                    enabled: AgentAnswers.changing === ""
                    onToggled: AgentAnswers.set(answers.agent.id, !answers.agent.answers)
                }
            }
        }
    }
    EmptyState {
        visible: AgentPrefs.looked && page.agents.length === 0
        width: page.width
        icon: "code"
        title: "No coding agents"
        body: AgentPrefs.missing.length ? "Choose one below. It appears here once it’s installed." : "Install one and it appears here."
    }
    AgentInstall { width: page.width }
    SettingsGroup {
        title: "Limits and budget"
        SettingsRow {
            key: "limitAlerts"
            label: "Limit alerts in the notch"; detail: "When an agent nears or hits its cap"
            Toggle { on: Settings.limitAlerts; onToggled: Settings.set("limitAlerts", !Settings.limitAlerts) }
        }
        SettingsRow {
            key: "limitThreshold"
            visible: Settings.limitAlerts
            label: "Alert at this much used"
            Segmented {
                options: [70, 80, 90].map(n => ({ id: String(n), label: n + "%" }))
                current: String(Settings.limitThreshold)
                onPicked: id => Settings.set("limitThreshold", Number(id))
            }
        }
        SettingsRow {
            key: "limitLapseHints"
            visible: Settings.limitAlerts
            label: "Unused quota hints"; detail: "One quiet moment when a week or month resets soon with a lot left"
            Toggle { on: Settings.limitLapseHints; onToggled: Settings.set("limitLapseHints", !Settings.limitLapseHints) }
        }
        SettingsRow {
            key: "agentBudget"
            label: "Daily agent budget"; detail: "Estimated at list prices"
            Segmented {
                options: [0, 10, 25, 50, 100].map(n => ({ id: String(n), label: n ? "$" + n : "Off" }))
                current: String(Settings.agentBudget)
                onPicked: id => Settings.set("agentBudget", Number(id))
            }
        }
    }
    SettingsGroup {
        title: "Assistant"
        SettingsRow {
            label: "Local assistant"; detail: Settings.assistantOptIn ? "Opens with " + KeyBinds.chordFor("SUPER+CTRL+SHIFT+A") : "Off"
            Toggle {
                on: Settings.assistantOptIn
                onToggled: {
                    Settings.set("assistantOptIn", !Settings.assistantOptIn);
                    if (Settings.assistantOptIn) Settings.set("seenAssistantPrompt", true);
                }
            }
        }
        SettingsRow {
            key: "assistantTerminal"
            label: "Include the terminal's last command"
            detail: "Last command and output, secrets removed"
            Toggle { on: Settings.assistantTerminal; onToggled: Settings.set("assistantTerminal", !Settings.assistantTerminal) }
        }
        SettingsRow {
            label: "Crash diagnosis"
            detail: "Find out why an app crashed, on this computer"
        }
    }
}
