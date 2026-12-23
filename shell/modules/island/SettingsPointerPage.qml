import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.config
import qs.components
import qs.components.ui
import qs.services

Column {
    id: ptCol
    spacing: 18
    readonly property string kuwai: Paths.bin + "/kuwai"
    readonly property var kv: SessionState.values
    readonly property var defaults: ({ speed: "-0.5", accel: "flat", "mouse-natural": "off", "trackpad-natural": "on", tap: "on", "trackpad-scroll": "0.7" })
    function get(k) { return kv["ptr." + k] || defaults[k]; }
    function set(k, v) { Quickshell.execDetached([kuwai, "pointer", k, String(v)]); }
    property bool hasTrackpad: false
    Process {
        running: ptCol.visible
        command: [Paths.bin + "/kuwai-doctor", "--touchpads"]
        stdout: StdioCollector { onStreamFinished: ptCol.hasTrackpad = Number(text.trim()) > 0 }
    }
    property real pendingSpeed: 0
    Timer { id: speedLater; interval: 200; onTriggered: ptCol.set("speed", ptCol.pendingSpeed.toFixed(2)) }

    SettingsGroup {
        title: "Pointer"
        SettingsRow {
            label: "Speed"
            detail: "How far the pointer moves"
            Slider {
                Layout.fillWidth: true; Layout.preferredWidth: Theme.sp(180); Layout.maximumWidth: Theme.sp(180); implicitHeight: Theme.sp(28)
                Accessible.name: "Pointer speed, " + valueText
                from: -1; to: 1
                value: Number(ptCol.get("speed"))
                valueText: Math.round((value + 1) * 50) + "%"
                onMoved: v => { ptCol.pendingSpeed = v; speedLater.restart(); }
            }
        }
        SettingsRow {
            label: "Acceleration"
            detail: "Faster moves go further"
            Segmented {
                options: [{ id: "flat", label: "Off" }, { id: "adaptive", label: "On" }]
                current: ptCol.get("accel")
                onPicked: id => ptCol.set("accel", id)
            }
        }
        SettingsRow {
            label: "Natural scrolling with a mouse"
            detail: "The page follows the wheel"
            Toggle { on: ptCol.get("mouse-natural") === "on"; onToggled: ptCol.set("mouse-natural", on ? "off" : "on") }
        }
    }
    SettingsGroup {
        visible: ptCol.hasTrackpad
        title: "Trackpad"
        SettingsRow {
            label: "Natural scrolling"
            detail: "Content moves with your fingers"
            Toggle { on: ptCol.get("trackpad-natural") === "on"; onToggled: ptCol.set("trackpad-natural", on ? "off" : "on") }
        }
        SettingsRow {
            label: "Tap to click"
            detail: "Two fingers right-click"
            Toggle { on: ptCol.get("tap") === "on"; onToggled: ptCol.set("tap", on ? "off" : "on") }
        }
        SettingsRow {
            label: "Scrolling speed"
            Segmented {
                options: [{ id: "0.4", label: "Slow" }, { id: "0.7", label: "Normal" }, { id: "1.2", label: "Fast" }]
                current: ptCol.get("trackpad-scroll")
                onPicked: id => ptCol.set("trackpad-scroll", id)
            }
        }
    }
}
