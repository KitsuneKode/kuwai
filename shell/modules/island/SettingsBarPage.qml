import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services

Column {
    required property var settings
    spacing: 18
    SettingsGroup {
        SettingsRow {
            label: "Top bar"; detail: "The island, or Waybar"
            Segmented {
                options: [{ id: "waybar", label: "Waybar" }, { id: "island", label: "Island" }]
                current: Settings.bar
                onPicked: id => Quickshell.execDetached([settings.kuwai, "bar", id])
            }
        }
        SettingsRow {
            key: "islandStyle"
            label: "Shape"; detail: "Floating, or hanging from the top"
            Segmented {
                options: [{ id: "floating", label: "Island" }, { id: "notch", label: "Notch" }]
                current: Settings.islandStyle
                onPicked: id => Settings.set("islandStyle", id)
            }
        }
        SettingsRow {
            key: "islandSplit"
            label: "Separate pills"; detail: "Agents, music and news beside the island"
            Toggle { on: Settings.islandSplit; onToggled: Settings.set("islandSplit", !Settings.islandSplit) }
        }
        SettingsRow {
            key: "quietPills"
            enabled: Settings.islandSplit
            label: "Group background activity"; detail: "One pill per side. Hover to see the list or scroll to switch."
            Toggle { on: Settings.quietPills; label: "Group background activity"; onToggled: Settings.set("quietPills", !Settings.quietPills) }
        }
        SettingsRow {
            key: "pillRotation"
            enabled: Settings.islandSplit && !Theme.reduceMotion
            label: "Cycle stacked pills"
            detail: Theme.reduceMotion ? "Paused by Reduce Motion. Scroll to switch." : "On change shows each item once. Hover to pause."
            Segmented {
                label: "Cycle stacked pills"
                options: [{id:"manual", label:"Manual"}, {id:"changes", label:"On change"}, {id:"always", label:"Always"}]
                current: Settings.pillRotation
                onPicked: id => Settings.set("pillRotation", id)
            }
        }
        SettingsRow {
            key: "restWorkspaces"
            label: "Workspaces at rest"; detail: "Capsules beside the clock"
            Toggle { on: Settings.restWorkspaces; onToggled: Settings.set("restWorkspaces", !Settings.restWorkspaces) }
        }
        SettingsRow {
            key: "restStatus"
            label: "Signal and battery at rest"
            Toggle { on: Settings.restStatus; onToggled: Settings.set("restStatus", !Settings.restStatus) }
        }
        SettingsRow {
            key: "restMedia"
            label: "Music at rest"; detail: "Art and bars beside the island"
            Toggle { on: Settings.restMedia; onToggled: Settings.set("restMedia", !Settings.restMedia) }
        }
        SettingsRow {
            key: "workspaceCount"
            label: "Workspaces shown"; detail: "More appear as they fill"
            Segmented {
                options: [3, 5, 7, 10].map(n => ({ id: String(n), label: String(n) }))
                current: String(Settings.workspaceCount)
                onPicked: id => Settings.set("workspaceCount", Number(id))
            }
        }
        SettingsRow {
            key: "limitAlerts"
            label: "Limit alerts in the notch"; detail: "When an agent nears or hits its cap"
            Toggle { on: Settings.limitAlerts; onToggled: Settings.set("limitAlerts", !Settings.limitAlerts) }
        }
        SettingsRow {
            key: "limitThreshold"
            visible: Settings.limitAlerts
            label: "Alert at"; detail: "How much is used first"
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
        SettingsRow {
            key: "commandDoneAfter"
            label: "Finished commands"; detail: "A kitty pane you're not looking at, after"
            Segmented {
                options: [0, 10, 30, 60].map(n => ({ id: String(n), label: n === 0 ? "Off" : n < 60 ? n + " s" : n / 60 + " min" }))
                current: String(Settings.commandDoneAfter)
                onPicked: id => Settings.set("commandDoneAfter", Number(id))
            }
        }
    }
    SettingsGroup {
        title: "On hover"
        SettingsRow {
            key: "restWeather"
            label: "Weather"; detail: "For " + (Settings.weatherLocation || Weather.place || "where you are")
            Toggle { on: Settings.restWeather; onToggled: Settings.set("restWeather", !Settings.restWeather) }
        }
        SettingsRow {
            key: "hoverMedia"
            label: "Now playing"; detail: "The media card under the clock"
            Toggle { on: Settings.hoverMedia; onToggled: Settings.set("hoverMedia", !Settings.hoverMedia) }
        }
        SettingsRow {
            key: "hoverView"
            label: "Hover shows"; detail: Settings.hoverView === "full" ? "Everything at once" : "A glance; click for everything"
            Segmented {
                options: [{ id: "glance", label: "A glance" }, { id: "full", label: "Everything" }]
                current: Settings.hoverView
                onPicked: id => Settings.set("hoverView", id)
            }
        }
        SettingsRow {
            key: "hoverDelay"
            label: "Hover delay"; detail: "Before the island grows"
            Segmented {
                options: [0, 120, 220, 400].map(n => ({ id: String(n), label: n ? n + " ms" : "None" }))
                current: String(Settings.hoverDelay)
                onPicked: id => Settings.set("hoverDelay", Number(id))
            }
        }
    }
}
