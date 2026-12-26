// The design system on one sheet (docs/DESIGN.md): every primitive in
// components/ui and the shared controls, in their states. Shown by
// `qs ipc … call test gallery` for a screenshot; never takes the keyboard.
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.components
import qs.components.ui

PanelWindow {
    id: win
    anchors { top: true; left: true }
    margins { top: 80; left: 80 }
    implicitWidth: 720
    implicitHeight: sheet.implicitHeight + 48
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "kuwai-gallery"
    mask: Region {}                      // click-through: it is only a picture

    Rectangle {
        anchors.fill: parent
        radius: Theme.r4
        color: Theme.glassSolid
        border.width: 1; border.color: Theme.cardEdge
    }
    Column {
        id: sheet
        x: 24; y: 24
        width: parent.width - 48
        spacing: Theme.s4

        Label { text: "Buttons"; size: Theme.tCaption; weight: Theme.wSemibold; color: Theme.textTertiary }
        Row {
            spacing: Theme.s3
            Button { text: "Update 31"; kind: "primary" }
            Button { text: "Keep mine"; kind: "secondary" }
            Button { text: "Remove"; kind: "danger" }
            Button { text: "Details"; kind: "quiet" }
            Button { text: "Disabled"; enabled: false }
        }
        Label { text: "Chips"; size: Theme.tCaption; weight: Theme.wSemibold; color: Theme.textTertiary }
        Row {
            spacing: Theme.s2
            Chip { text: "Security"; tone: Theme.red; icon: "shield-check" }
            Chip { text: "Needs you"; tone: Theme.orange }
            Chip { text: "Up to date"; tone: Theme.green }
            Chip { text: "AUR"; tone: Theme.textSecondary }
            Chip { text: "Selected"; tone: Theme.accent }
        }
        Label { text: "Notices"; size: Theme.tCaption; weight: Theme.wSemibold; color: Theme.textTertiary }
        Notice { icon: "warning"; title: "Reboot to finish"; detail: "The kernel changed (6.18 → 6.19). Your session stays as it is until then."; action: "Reboot"; tone: Theme.orange }
        Notice { icon: "x-circle"; title: "The update failed"; detail: "A mirror timed out. Nothing was changed."; tone: Theme.red }
        Notice { icon: "check"; title: "Everything is up to date"; tone: Theme.green }
        Label { text: "Card · Meter · Tiles · Toggle"; size: Theme.tCaption; weight: Theme.wSemibold; color: Theme.textTertiary }
        Card {
            Meter { title: "Memory"; value: 0.62; detail: "9.8 of 16 GB" }
            Meter { title: "Disk"; value: 0.93; detail: "12 GB free" }
        }
        Row {
            spacing: Theme.s2
            Tile { icon: "coffee"; label: "Caffeine"; on: true }
            Tile { icon: "moon-stars"; label: "Do Not Disturb"; on: false }
            Tile { icon: "moon-stars"; label: "Night light"; on: false }
            Toggle { anchors.verticalCenter: parent.verticalCenter; on: true; label: "Example" }
            Toggle { anchors.verticalCenter: parent.verticalCenter; on: false; label: "Example" }
        }
        Row {
            spacing: Theme.s2
            ControlTile { width: 220; icon: "wifi-high"; title: "Wi‑Fi"; subtitle: "Home 5G"; on: true; tone: Theme.blue; expandable: true }
            ControlTile { width: 220; icon: "bluetooth"; title: "Bluetooth"; subtitle: "AirPods Pro"; on: true; tone: Theme.blue }
            ControlTile { width: 220; icon: "moon-stars"; title: "Night Shift"; subtitle: "Off"; on: false; tone: Theme.orange }
        }
    }
}
