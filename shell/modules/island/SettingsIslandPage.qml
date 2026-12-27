import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.config
import qs.components
import qs.components.ui
import qs.services

Column {
    required property var settings
    spacing: 18
    SettingsGroup {
        title: "At rest"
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
            id: styleRow
            readonly property string style: Settings.islandTucked ? "hidden" : Settings.islandRest === "full" ? "full" : "minimal"
            label: "Style at rest"
            keys: ["islandRest", "islandTucked"]
            detail: style === "hidden" ? "Shows near the top or when needed"
                  : style === "full" ? "Workspaces, time and status"
                  : "Time and live activities"
            Segmented {
                options: [{ id: "minimal", label: "Minimal" }, { id: "hidden", label: "Hidden" }, { id: "full", label: "Everything" }]
                current: styleRow.style
                onPicked: id => {
                    Settings.set("islandTucked", id === "hidden");
                    Settings.set("islandRest", id === "full" ? "full" : "minimal");
                }
            }
        }
        SettingsRow {
            key: "onlyNeeded"
            label: "Only what needs you"; detail: "Working agents, limits and updates wait inside until you open it."
            Toggle { on: Settings.onlyNeeded; label: "Only what needs you"; onToggled: Settings.set("onlyNeeded", !Settings.onlyNeeded) }
        }
        SettingsRow {
            key: "restWorkspaces"
            label: "Workspaces at rest"; detail: "Capsules beside the clock"
            Toggle { on: Settings.restWorkspaces; onToggled: Settings.set("restWorkspaces", !Settings.restWorkspaces) }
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
            key: "islandProximity"
            label: "Reveal on approach"; detail: Settings.islandProximity ? "As the pointer nears the top" : "Only at the top edge"
            Toggle { on: Settings.islandProximity; onToggled: Settings.set("islandProximity", !Settings.islandProximity) }
        }
        SettingsRow {
            label: "Top bar"; detail: "The island, or Waybar"
            Segmented {
                options: [{ id: "waybar", label: "Waybar" }, { id: "island", label: "Island" }]
                current: Settings.bar
                onPicked: id => Quickshell.execDetached([settings.kuwai, "bar", id])
            }
        }
    }
    SettingsGroup {
        title: "Panels"
        SettingsRow {
            key: "settingsPlace"
            label: "Open Settings in"
            Segmented {
                options: [{ id: "notch", label: "Notch" }, { id: "window", label: "Window" }]
                current: Settings.settingsPlace
                onPicked: id => Settings.set("settingsPlace", id)
            }
        }
        SettingsRow {
            key: "agentsPlace"
            label: "Open Agents in"
            Segmented {
                options: [{ id: "notch", label: "Notch" }, { id: "window", label: "Window" }]
                current: Settings.agentsPlace
                onPicked: id => Settings.set("agentsPlace", id)
            }
        }
    }
    SettingsGroup {
        title: "On hover"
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
        SettingsRow {
            key: "hoverMedia"
            label: "Now playing"; detail: "The media card under the clock"
            Toggle { on: Settings.hoverMedia; onToggled: Settings.set("hoverMedia", !Settings.hoverMedia) }
        }
        SettingsRow {
            key: "restWeather"
            label: "Weather"; detail: "For " + (Settings.weatherLocation || Weather.place || "where you are")
            Toggle { on: Settings.restWeather; onToggled: Settings.set("restWeather", !Settings.restWeather) }
        }
        SettingsRow {
            key: "weatherLocation"
            visible: Settings.restWeather
            label: "Weather for"
            detail: Settings.weatherLocation ? "" : Weather.place ? "Found: " + Weather.place : "Found from your connection"
            Field {
                implicitWidth: Theme.sp(190)
                placeholder: "Town or city"
                name: "Weather for"
                text: Settings.weatherLocation
                maximumLength: 80
                onAccepted: if (text.trim() === "") Settings.reset("weatherLocation"); else Settings.set("weatherLocation", text.trim())
            }
        }
        SettingsRow {
            label: "Quick switch"; detail: "First: " + (({ caffeine: "Caffeine", dnd: "Do Not Disturb", focus: "Do Not Disturb", mic: "Microphone", speaker: "Sound", night: "Night Shift", display: "Display", assistant: "Assistant" })[Settings.quickPrimary || "caffeine"] || Settings.quickPrimary)
        }
    }
    SettingsGroup {
        title: "Fox"
        SettingsRow {
            key: "desktopCompanion"
            label: "Desktop companion"
            detail: Settings.desktopCompanion
                ? "Reacts silently to agents, volume, battery, idle and late night"
                : "Off · reactions for agents, volume, battery, idle and late night"
            Toggle { on: Settings.desktopCompanion; label: "Desktop companion"; onToggled: Settings.set("desktopCompanion", !Settings.desktopCompanion) }
        }
        SettingsRow {
            key: "notchFox"
            enabled: !Settings.desktopCompanion
            label: "Fox in the notch"
            detail: Settings.desktopCompanion ? "Replaced while Desktop companion is on"
                  : Settings.notchFox === "off" ? "Never shows"
                  : Settings.notchFox === "lively" ? "Says hello at the notch, and shows up for shorter jobs too"
                  : "Says hello at the notch, and when something needs you or a long job is done"
            Segmented {
                options: [{ id: "off", label: "Off" }, { id: "quiet", label: "Quiet" }, { id: "lively", label: "Lively" }]
                current: Settings.notchFox
                onPicked: id => Settings.set("notchFox", id)
            }
        }
    }
    SettingsGroup {
        title: "Beside the island"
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
            key: "commandDoneAfter"
            label: "Finished commands"; detail: "In a terminal you're not looking at, after"
            Segmented {
                options: [0, 10, 30, 60].map(n => ({ id: String(n), label: n === 0 ? "Off" : n < 60 ? n + " s" : n / 60 + " min" }))
                current: String(Settings.commandDoneAfter)
                onPicked: id => Settings.set("commandDoneAfter", Number(id))
            }
        }
        SettingsRow {
            key: "sweepMark"
            label: "Idle projects mark"; detail: "When old build folders can go"
            Toggle { on: Settings.sweepMark; label: "Idle projects mark"; onToggled: Settings.set("sweepMark", !Settings.sweepMark) }
        }
        SettingsRow {
            key: "sweepMinGB"
            visible: Settings.sweepMark
            label: "Show the idle mark from"; detail: "How much idle space is worth a mark"
            Segmented {
                options: [5, 10, 20, 50].map(n => ({ id: String(n), label: n + " GB" }))
                current: String(Settings.sweepMinGB)
                onPicked: id => Settings.set("sweepMinGB", Number(id))
            }
        }
    }
    SettingsGroup {
        id: perScreenGroup
        title: "Per screen"
        visible: Quickshell.screens.length > 0
        property string pickedScreen: Island.screen || (Quickshell.screens[0] ? Quickshell.screens[0].name : "")
        readonly property string activeScreen: {
            const names = Quickshell.screens.map(s => s.name);
            return names.indexOf(pickedScreen) >= 0 ? pickedScreen : (names[0] || "");
        }
        readonly property var screenOptions: Quickshell.screens.map(s => {
            const hm = Hyprland.monitorFor(s);
            const make = ((hm && hm.lastIpcObject ? hm.lastIpcObject.make : "") || "").split(" ")[0];
            const name = s.name.startsWith("eDP") ? "Laptop" : (make || s.name);
            return { id: s.name, label: name + " (" + s.name + ")" };
        })
        readonly property var sp: Settings.islandFor(activeScreen)
        SettingsRow {
            visible: perScreenGroup.screenOptions.length > 1
            label: "Monitor"
            detail: "Override how the island looks on one screen"
            Segmented {
                options: perScreenGroup.screenOptions
                current: perScreenGroup.activeScreen
                onPicked: id => perScreenGroup.pickedScreen = id
            }
        }
        SettingsRow {
            label: "Style on this screen"
            detail: perScreenGroup.sp.overrides.look ? "Custom for " + perScreenGroup.activeScreen : "Follows default above"
            Segmented {
                options: [{ id: "default", label: "Default" }, { id: "minimal", label: "Minimal" }, { id: "hidden", label: "Hidden" }, { id: "full", label: "Everything" }]
                current: perScreenGroup.sp.overrides.look || "default"
                onPicked: id => Settings.setIslandScreen(perScreenGroup.activeScreen, "look", id)
            }
        }
        SettingsRow {
            label: "Shape on this screen"
            detail: perScreenGroup.sp.overrides.shape ? "Custom for " + perScreenGroup.activeScreen : "Follows default shape"
            Segmented {
                options: [{ id: "default", label: "Default" }, { id: "notch", label: "Notch" }, { id: "floating", label: "Island" }]
                current: perScreenGroup.sp.overrides.shape || "default"
                onPicked: id => Settings.setIslandScreen(perScreenGroup.activeScreen, "shape", id)
            }
        }
        SettingsRow {
            label: "Separate pills on this screen"
            detail: perScreenGroup.sp.overrides.split ? "Custom for " + perScreenGroup.activeScreen : "Follows default pills"
            Segmented {
                options: [{ id: "default", label: "Default" }, { id: "on", label: "On" }, { id: "off", label: "Off" }]
                current: perScreenGroup.sp.overrides.split || "default"
                onPicked: id => Settings.setIslandScreen(perScreenGroup.activeScreen, "split", id)
            }
        }
        SettingsRow {
            label: "Live activities on this screen"
            detail: perScreenGroup.sp.activities === "focused" ? "Shown only while this screen has focus"
                  : perScreenGroup.sp.activities === "quiet" ? "Only urgent alerts, privacy dots and panels"
                  : "Music, agents and news shown at rest"
            Segmented {
                options: [{ id: "all", label: "All" }, { id: "focused", label: "Focused" }, { id: "quiet", label: "Quiet" }]
                current: perScreenGroup.sp.activities
                onPicked: id => Settings.setIslandScreen(perScreenGroup.activeScreen, "activities", id === "all" ? "default" : id)
            }
        }
        SettingsRow {
            visible: perScreenGroup.sp.customized
            label: "Reset " + perScreenGroup.activeScreen
            detail: "Follow the global island settings again"
            Button {
                height: Theme.sp(30)
                size: Theme.tSub
                text: "Reset"
                onClicked: Settings.resetIslandScreen(perScreenGroup.activeScreen)
            }
        }
    }
    SettingsGroup {
        title: "Screen recording"
        SettingsRow {
            key: "recordControls"
            label: "Recording controls"
            detail: Settings.recordControls === "everywhere" ? "Always show controls. Reaper hides them on screens it records."
                  : Settings.recordControls === "reach" ? "Show controls near the pointer. Reaper hides them on screens it records."
                  : "Keep controls on unrecorded screens. Reaper also hides the red dot on recorded screens."
            Segmented {
                options: [{ id: "away", label: "Keep clean" }, { id: "reach", label: "On approach" }, { id: "everywhere", label: "Always" }]
                current: Settings.recordControls
                onPicked: id => Settings.set("recordControls", id)
            }
        }
    }
}
