import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../config/displayText.mjs" as DisplayText
import "../../services/screenPlace.mjs" as Place

Column {
    id: dpCol
    required property var settings
    spacing: 18
    readonly property var screens: Display.screenConfigs
    readonly property bool read: Display.screenConfigsRead
    function load() { Display.loadScreenConfigs(); }
    Component.onCompleted: load()
    function set(name, field, value, prevValue) {
        Display.applyScreenChange(name, field, value, prevValue);
    }
    Label {
        width: parent.width
        wrapMode: Text.Wrap
        visible: dpCol.screens.length === 0 && !dpCol.read
        text: "Reading your screens…"
        size: Theme.tSub; color: Theme.textTertiary
    }
    Notice {
        visible: dpCol.screens.length === 0 && dpCol.read
        icon: "warning"
        title: "Couldn't read your screens"
        detail: ""
        action: "Read screens again"
        onActed: { Display.screenConfigsRead = false; dpCol.load(); }
    }
    Repeater {
        model: dpCol.screens
        SettingsGroup {
            id: scrGroup
            required property var modelData
            readonly property string textChoice: Settings.textByScreen[modelData.name] || "follow"
            readonly property string effectiveMode: textChoice === "follow" ? Settings.textRendering : textChoice
            readonly property string place: modelData.place || "extend"
            title: modelData.description ? modelData.description + " · " + modelData.name : modelData.name
            SettingsRow {
                visible: Place.placeable(dpCol.screens, scrGroup.modelData.name)
                label: "Arrangement"
                detail: Place.placeDetail(scrGroup.place, dpCol.screens)
                Segmented {
                    label: "Arrangement of " + scrGroup.modelData.name
                    options: Place.PLACES
                    current: scrGroup.place
                    onPicked: id => dpCol.set(scrGroup.modelData.name, "place", id, scrGroup.place)
                }
            }
            SettingsRow {
                label: "Scale"
                detail: DisplayText.workspace(scrGroup.modelData.size, scrGroup.modelData.scale) + " workspace"
                Segmented {
                    readonly property var opts: DisplayText.scales(scrGroup.modelData.scale, scrGroup.modelData.size)
                    options: opts
                    current: String((opts.find(o => Math.abs(Number(o.id) - scrGroup.modelData.scale) < 0.0001) || opts[0] || { id: "" }).id)
                    onPicked: id => dpCol.set(scrGroup.modelData.name, "scale", id, scrGroup.modelData.scale)
                }
            }
            SettingsRow {
                visible: scrGroup.modelData.rates.length > 1
                label: "Refresh rate"
                detail: DisplayText.frameTime(scrGroup.modelData.rate)
                Segmented {
                    options: scrGroup.modelData.rates.map(r => ({ id: String(r), label: r + " Hz" }))
                    current: String(scrGroup.modelData.rate)
                    onPicked: id => dpCol.set(scrGroup.modelData.name, "rate", id, scrGroup.modelData.rate)
                }
            }
            SettingsRow {
                label: "Screen text"
                detail: (scrGroup.textChoice === "follow" ? "Uses " + scrGroup.effectiveMode + " · " : "") + (scrGroup.effectiveMode === "adaptive"
                    ? (Math.round(Theme.tCaption * Theme.textScale) * scrGroup.modelData.scale <= Theme.tFootnote ? "Stronger small text" : "Regular weight at this scale")
                    : scrGroup.effectiveMode === "smooth" ? "Natural letter shapes" : "Vertically aligned letters")
                Segmented {
                    label: "Screen text on " + scrGroup.modelData.name
                    options: [{ id: "follow", label: "Global" }, { id: "standard", label: "Standard" },
                              { id: "adaptive", label: "Adaptive" }, { id: "smooth", label: "Smooth" }]
                    current: scrGroup.textChoice
                    onPicked: id => Settings.setScreenText(scrGroup.modelData.name, id)
                }
            }
            SettingsRow {
                label: "Color profile"
                detail: Display.profileDetail(scrGroup.modelData)
            }
            SettingsRow {
                visible: !!scrGroup.modelData.profile
                label: "Keep profile on in SDR"
                detail: "Applies outside Accurate too, except in Game"
                Toggle {
                    label: "Keep the profile on in SDR except in Game"
                    on: scrGroup.modelData.profileUse === "always"
                    onToggled: Display.setProfileUse(scrGroup.modelData.name, scrGroup.modelData.profileUse !== "always")
                }
            }
            SettingsRow {
                visible: scrGroup.modelData.changed
                label: "Changed here"
                detail: "Differs from the saved layout"
                Button { height: Theme.sp(30); size: Theme.tSub; text: "Preview saved"; onClicked: dpCol.set(scrGroup.modelData.name, "preview", "", "") }
            }
        }
    }
    SettingsGroup {
        title: "Brightness"
        SettingsRow {
            key: "screenDim"
            label: "Dim below the backlight"
            detail: "Darker than the screen’s own lowest setting"
            Toggle { on: Settings.screenDim; label: "Dim below the backlight"; onToggled: Settings.set("screenDim", !Settings.screenDim) }
        }
    }
    SettingsGroup {
        title: "Workspaces"
        SettingsRow {
            label: "Workspaces on several screens"
            detail: Island.desktops ? "Every screen switches at once"
                                    : "Each screen switches on its own"
            Segmented {
                options: [{ id: "per_screen", label: "Per screen" }, { id: "desktops", label: "All together" }]
                current: Island.desktops ? "desktops" : "per_screen"
                onPicked: id => Quickshell.execDetached([Paths.bin + "/kuwai", "feature", "desktops", id === "desktops" ? "on" : "off"])
            }
        }
        SettingsRow {
            label: "Keys for workspaces"
            detail: KeyBinds.chordFor("SUPER+1") + "…" + KeyBinds.capsFor("SUPER+0").slice(-1).join("") + ", and more"
            Button { height: Theme.sp(30); size: Theme.tSub; text: "Shortcuts"; onClicked: { Island.shortcutsQuery = "workspace"; dpCol.settings.goTo("shortcuts"); } }
        }
    }
}
