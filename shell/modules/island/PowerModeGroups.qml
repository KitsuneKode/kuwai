import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/power.mjs" as Power

Column {
    id: groups
    spacing: 18

    readonly property string kuwai: Paths.bin + "/kuwai"
    readonly property var choices: Power.PROFILES.map(id => ({ id: id, label: Power.LABELS[id] }))
    function place(sit) { return sit === "docked" ? "Docked" : sit === "battery" ? "On battery" : "Plugged in"; }
    readonly property bool firmwareOwn: PowerMode.fw.profile === "" && PowerMode.fw.id !== ""

    Component.onCompleted: { PowerMode.watchingNvidia = true; PowerMode.recheck(); }
    Component.onDestruction: PowerMode.watchingNvidia = false

    SettingsGroup {
        title: "Performance"
        SettingsRow {
            label: "Power mode"
            detail: !PowerMode.available
                ? (PowerMode.fw.label ? "The laptop's own mode: " + PowerMode.fw.label + " (Fn+Q). Power modes aren't set up on this computer yet." : "Power modes aren't set up on this computer yet")
                : groups.firmwareOwn ? PowerMode.fw.label + ", chosen with Fn+Q. Pick a mode to leave it."
                : PowerMode.degraded || (groups.place(PowerMode.sit) + " now" + (PowerMode.fw.label && PowerMode.fw.label !== PowerMode.label ? " · the laptop's own mode is " + PowerMode.fw.label : ""))
            Segmented {
                visible: PowerMode.available
                options: groups.choices
                current: groups.firmwareOwn ? "" : PowerMode.profile
                onPicked: id => PowerMode.set(id)
            }
        }
        SettingsRow {
            key: "powerAuto"
            label: "Switch by itself"
            detail: Settings.powerAuto ? "Docked, plugged in or on battery: each gets the mode it last had there, Fn+Q included" : "The mode stays where you put it"
            Toggle { on: Settings.powerAuto; label: "Switch by itself"; onToggled: Settings.set("powerAuto", !Settings.powerAuto) }
        }
        Repeater {
            model: Power.SITUATIONS
            SettingsRow {
                id: sitRow
                required property string modelData
                readonly property string prefKey: Power.SITUATION_KEYS[modelData]
                visible: Settings.powerAuto
                key: prefKey
                label: groups.place(modelData)
                detail: (modelData === "docked" ? "On power with the external screen" : modelData === "battery" ? "Unplugged" : "On power, laptop screen only")
                    + (PowerMode.sit === modelData ? " · now" : "")
                Segmented {
                    options: groups.choices
                    current: Settings[sitRow.prefKey] || ""
                    onPicked: id => { Settings.set(sitRow.prefKey, id); if (PowerMode.sit === sitRow.modelData) PowerMode.set(id); }
                }
            }
        }
    }

    SettingsGroup {
        title: "Graphics"
        SettingsRow {
            label: "This session"
            detail: PowerMode.gpu.profile ? Power.gpuText(PowerMode.gpu.profile, PowerMode.gpu.primary) : "Chosen when you log in"
            Chip {
                visible: PowerMode.gpu.profile !== ""
                text: Power.SITUATION_LABELS[PowerMode.gpu.profile] || ""
                tone: PowerMode.gpu.profile === "battery" ? Theme.green : Theme.textSecondary
            }
        }
        SettingsRow {
            visible: PowerMode.gpu.profile !== "" && PowerMode.gpuNext !== PowerMode.gpu.profile
            label: "Next login"
            detail: Power.gpuText(PowerMode.gpuNext, PowerMode.gpuNext === "docked" ? "nvidia" : "intel") + ". The screens are drawn by one GPU for a whole session, so this waits until you log out; your windows stay until then."
            Chip { text: Power.SITUATION_LABELS[PowerMode.gpuNext] || ""; tone: Theme.orange }
        }
        SettingsRow {
            label: "Drawn by"
            detail: PowerMode.gpuChoice === "nvidia" ? "NVIDIA always: smoothest, more battery"
                : PowerMode.gpuChoice === "intel" ? "Intel always: the external screen gets a copy from it"
                : "NVIDIA when an external screen is plugged in at login, Intel otherwise. Apps that ask for the fast GPU still get it."
            Segmented {
                options: [{ id: "auto", label: "Automatic" }, { id: "intel", label: "Intel" }, { id: "nvidia", label: "NVIDIA" }]
                current: PowerMode.gpuChoice
                onPicked: id => { Quickshell.execDetached([groups.kuwai, "gpu", id]); later.restart(); }
            }
        }
        SettingsRow {
            visible: PowerMode.nvidia.id !== "none"
            label: "NVIDIA GPU"
            detail: PowerMode.nvidia.text
            Chip {
                text: PowerMode.nvidia.id === "asleep" ? "Off" : PowerMode.nvidia.id === "stuck" ? "Always on" : "On"
                tone: PowerMode.nvidia.id === "asleep" ? Theme.green : PowerMode.nvidia.id === "stuck" ? Theme.orange : Theme.textSecondary
            }
        }
    }
    Timer { id: later; interval: 400; onTriggered: PowerMode.recheck() }
}
