import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.config
import qs.components
import qs.components.ui
import qs.services

Column {
    spacing: 18
    SettingsGroup {
        title: "The island at rest"
        SettingsRow {
            id: styleRow
            readonly property string style: Settings.islandTucked ? "hidden" : Settings.islandRest === "full" ? "full" : "minimal"
            label: "Style"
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
            key: "islandProximity"
            label: "Reveal on approach"; detail: Settings.islandProximity ? "As the pointer nears the top" : "Only at the top edge"
            Toggle { on: Settings.islandProximity; onToggled: Settings.set("islandProximity", !Settings.islandProximity) }
        }
        SettingsRow {
            label: "Quick switch"; detail: "First: " + (({ caffeine: "Caffeine", dnd: "Do Not Disturb", focus: "Do Not Disturb", mic: "Microphone", speaker: "Sound", night: "Night Shift", display: "Display", assistant: "Assistant" })[Settings.quickPrimary || "caffeine"] || Settings.quickPrimary)
        }
    }
    SettingsGroup {
        title: "Moth"
        SettingsRow {
            key: "notchMoth"
            label: "Moth in the notch"
            detail: Settings.notchMoth === "off" ? "Never shows"
                  : Settings.notchMoth === "lively" ? "Also for shorter jobs, and it moves while it's here"
                  : "When something needs you or a long job is done"
            Segmented {
                options: [{ id: "off", label: "Off" }, { id: "quiet", label: "Quiet" }, { id: "lively", label: "Lively" }]
                current: Settings.notchMoth
                onPicked: id => Settings.set("notchMoth", id)
            }
        }
    }
    SettingsGroup {
        title: "Launcher"
        SettingsRow {
            key: "searchEngine"
            label: "Web search"
            detail: "Default engine in the launcher, or use !g, !ddg, !gh, !yt, !arch"
            Segmented {
                options: [{ id: "google", label: "Google" }, { id: "duckduckgo", label: "DuckDuckGo" }, { id: "kagi", label: "Kagi" }, { id: "perplexity", label: "Perplexity" }]
                current: Settings.searchEngine
                onPicked: id => Settings.set("searchEngine", id)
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
    SettingsGroup {
        title: "Meetings"
        SettingsRow {
            key: "meetingsInIsland"
            label: "Meetings in the island"; detail: Settings.meetingsInIsland ? "Time, level and captions in the island" : "In their own window"
            Toggle { on: Settings.meetingsInIsland; label: "Meetings in the island"; onToggled: Settings.set("meetingsInIsland", !Settings.meetingsInIsland) }
        }
        SettingsRow {
            key: "meetingOffers"
            label: "Offer to record calls"; detail: "Asks once; never records on its own"
            Toggle { on: Settings.meetingOffers; label: "Offer to record calls"; onToggled: Settings.set("meetingOffers", !Settings.meetingOffers) }
        }
        SettingsRow {
            label: "Past meetings"; detail: "Transcripts, summaries, and action items"
            Button { height: Theme.sp(30); size: Theme.tSub; text: "Open"; onClicked: { Meeting.startView = "past"; Island.open("meeting", Island.screen, Island.via, "island"); } }
        }
    }
    SettingsGroup {
        title: "Idle projects"
        SettingsRow {
            key: "sweepMark"
            label: "Idle projects mark"; detail: "When old build folders can go"
            Toggle { on: Settings.sweepMark; label: "Idle projects mark"; onToggled: Settings.set("sweepMark", !Settings.sweepMark) }
        }
        SettingsRow {
            key: "sweepMinGB"
            visible: Settings.sweepMark
            label: "Show it from"; detail: "How much idle space is worth a mark"
            Segmented {
                options: [5, 10, 20, 50].map(n => ({ id: String(n), label: n + " GB" }))
                current: String(Settings.sweepMinGB)
                onPicked: id => Settings.set("sweepMinGB", Number(id))
            }
        }
    }
}
