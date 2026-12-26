import QtQuick
import Quickshell
import Quickshell.Io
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

    readonly property bool hybrid: !!PowerMode.gpu.integrated && !!PowerMode.gpu.nvidiaPci
    readonly property string integratedName: PowerMode.gpu.integrated === "amd" ? "AMD" : "Intel"

    property var gaming: PanelCache.get("gaming") || ({ enabled: true, voxtypePaused: false, powerBefore: "" })
    function readGaming(text) {
        try {
            const g = JSON.parse(text);
            if (g && typeof g.enabled === "boolean") { gaming = g; PanelCache.put("gaming", g); }
        } catch (e) {}
    }
    function setGaming(on) {
        if (gamingProc.running) return;
        gamingProc.command = [Paths.bin + "/kuwai-gaming-services", on ? "enable" : "disable"];
        gamingProc.running = true;
    }
    Process {
        id: gamingProc
        command: [Paths.bin + "/kuwai-gaming-services", "status"]
        stdout: StdioCollector { onStreamFinished: groups.readGaming(text) }
    }

    Component.onCompleted: { PowerMode.watchingNvidia = true; PowerMode.recheck(); gamingProc.running = true; }
    Component.onDestruction: PowerMode.watchingNvidia = false

    SettingsGroup {
        visible: PowerMode.available
        title: "Performance"
        SettingsRow {
            label: "Power mode"
            detail: !PowerMode.available
                ? (PowerMode.fw.label ? PowerMode.fw.label + " (Fn+Q) · not set up yet" : "Not set up on this computer")
                : groups.firmwareOwn ? PowerMode.fw.label + ", chosen with Fn+Q"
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
            detail: Settings.powerAuto ? "Each place keeps its last mode" : "Stays where you put it"
            Toggle { on: Settings.powerAuto; label: "Switch by itself"; onToggled: Settings.set("powerAuto", !Settings.powerAuto) }
        }
        Repeater {
            model: Power.SITUATIONS
            SettingsRow {
                id: sitRow
                required property string modelData
                readonly property string prefKey: Power.SITUATION_KEYS[modelData]
                visible: Settings.powerAuto && (modelData !== "battery" || Battery.present)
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
        title: "Gaming"
        SettingsRow {
            label: "Gaming background services"
            detail: !groups.gaming.enabled ? "Gaming mode leaves dictation and the power mode alone"
                : groups.gaming.voxtypePaused || groups.gaming.powerBefore ? "Paused now: " + [groups.gaming.voxtypePaused ? "dictation" : "", groups.gaming.powerBefore ? "power mode on Performance" : ""].filter(x => x).join(", ")
                : "Gaming mode pauses dictation and switches to Performance"
            Toggle {
                on: groups.gaming.enabled
                enabled: !gamingProc.running
                label: "Pause background services in gaming mode"
                onToggled: groups.setGaming(!groups.gaming.enabled)
            }
        }
        SettingsRow {
            key: "gameClipSound"
            label: "Sound in game clips"
            detail: Settings.gameClipSound === "game" ? "Only the game. Your microphone is never recorded"
                : Settings.gameClipSound === "desktop" ? "Everything you hear, calls and music too. Not your microphone"
                : "Clips are silent"
            Segmented {
                label: "Sound in game clips"
                options: [{ id: "game", label: "Game" }, { id: "desktop", label: "Everything" }, { id: "none", label: "None" }]
                current: Settings.gameClipSound
                onPicked: id => Settings.set("gameClipSound", id)
            }
        }
    }

    SettingsGroup {
        title: "Graphics"
        SettingsRow {
            label: "This session"
            detail: PowerMode.gpu.profile ? Power.gpuText(PowerMode.gpu.profile, PowerMode.gpu.primary) : "Chosen when you log in"
            Chip {
                visible: groups.hybrid && PowerMode.gpu.profile !== ""
                text: Power.SITUATION_LABELS[PowerMode.gpu.profile] || ""
                tone: PowerMode.gpu.profile === "battery" ? Theme.green : Theme.textSecondary
            }
        }
        SettingsRow {
            visible: groups.hybrid && PowerMode.gpu.profile !== "" && PowerMode.gpuNext !== "" && PowerMode.gpuNext !== PowerMode.gpu.profile
            label: "Next login"
            detail: Power.gpuText(PowerMode.gpuNext, PowerMode.gpuNext === "docked" ? "nvidia" : PowerMode.gpu.integrated) + " · after you log out"
            Chip { text: Power.SITUATION_LABELS[PowerMode.gpuNext] || ""; tone: Theme.orange }
        }
        SettingsRow {
            visible: groups.hybrid
            label: "Drawn by"
            detail: PowerMode.gpuChoice === "nvidia" ? "Always use NVIDIA, even on battery"
                : PowerMode.gpuChoice !== "auto" ? groups.integratedName + " even with an external screen"
                : "Use NVIDIA when it drives a connected screen"
            Segmented {
                options: [{ id: "auto", label: "Automatic" }, { id: "igpu", label: groups.integratedName }, { id: "nvidia", label: "NVIDIA" }]
                current: PowerMode.gpuChoice === "intel" ? "igpu" : PowerMode.gpuChoice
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
