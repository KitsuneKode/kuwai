import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services

Column {
    spacing: 18
    SettingsGroup {
        SettingsRow {
            key: "notifSurface"
            label: "Where they appear"
            detail: Settings.notifSurface === "both" ? "In the island and as a toast" : "Urgent in the island, the rest as toasts"
            Segmented {
                options: [{ id: "one", label: "One place" }, { id: "both", label: "Both" }]
                current: Settings.notifSurface
                onPicked: id => Settings.set("notifSurface", id)
            }
        }
        SettingsRow {
            key: "notifFullscreen"
            label: "In fullscreen"
            detail: Settings.notifFullscreen === "off" ? "Everything waits in the center"
                  : Settings.notifFullscreen === "critical" ? "Only critical ones show"
                  : "Critical, warnings and messages show"
            Segmented {
                options: [{ id: "important", label: "Important" }, { id: "critical", label: "Critical" }, { id: "off", label: "Off" }]
                current: Settings.notifFullscreen
                onPicked: id => Settings.set("notifFullscreen", id)
            }
        }
        SettingsRow {
            key: "notifPrivacy"
            label: "Message privacy"
            detail: Settings.notifPrivacy === "always" ? "Messages show only who sent them"
                  : Settings.notifPrivacy === "never" ? "Messages show in full everywhere"
                  : "The lock screen shows only the sender"
            Segmented {
                options: [{ id: "lock", label: "Lock screen" }, { id: "always", label: "Always" }, { id: "never", label: "Never" }]
                current: Settings.notifPrivacy
                onPicked: id => Settings.set("notifPrivacy", id)
            }
        }
        SettingsRow {
            key: "notifToastInstantOpen"
            label: "Toast opens on first click"
            detail: Settings.notifToastInstantOpen ? "A click opens it" : "A click previews it first"
            Toggle {
                on: Settings.notifToastInstantOpen
                onToggled: Settings.set("notifToastInstantOpen", !Settings.notifToastInstantOpen)
            }
        }
        SettingsRow {
            key: "notifEngageReply"
            label: "Reply when toast opens"
            detail: Settings.notifEngageReply ? "Opens straight to the reply field" : "Shows Open and Reply first"
            Toggle {
                on: Settings.notifEngageReply
                onToggled: Settings.set("notifEngageReply", !Settings.notifEngageReply)
            }
        }
        SettingsRow {
            key: "notifKeepSeenHours"
            label: "Keep seen notifications"
            detail: "Dismissed but unread, in the center"
            Segmented {
                options: [{ id: "6", label: "6 h" }, { id: "24", label: "1 day" }, { id: "72", label: "3 days" }, { id: "0", label: "Until cleared" }]
                current: String(Settings.notifKeepSeenHours)
                onPicked: id => Settings.set("notifKeepSeenHours", Number(id))
            }
        }
    }
}
