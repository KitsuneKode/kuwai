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
            key: "quietHours"
            label: "Quiet hours"
            detail: Settings.quietHours ? "Do Not Disturb from " + Settings.quietFrom + " until " + Settings.quietUntil : "Turns on Do Not Disturb by itself at night"
            Toggle { on: Settings.quietHours; label: "Quiet hours"; onToggled: Settings.set("quietHours", !Settings.quietHours) }
        }
        SettingsRow {
            key: "quietFrom"
            visible: Settings.quietHours
            label: "From"
            Segmented {
                label: "Quiet hours from"
                options: ["21:00", "22:00", "23:00", "00:00"].map(t => ({ id: t, label: t }))
                current: Settings.quietFrom
                onPicked: id => Settings.set("quietFrom", id)
            }
        }
        SettingsRow {
            key: "quietUntil"
            visible: Settings.quietHours
            label: "Until"
            Segmented {
                label: "Quiet hours until"
                options: ["06:00", "07:00", "08:00", "09:00"].map(t => ({ id: t, label: t }))
                current: Settings.quietUntil
                onPicked: id => Settings.set("quietUntil", id)
            }
        }
    }
    SettingsGroup {
        title: "How they show"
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
        SettingsRow {
            key: "awayRecap"
            label: "While you were away"
            detail: "One line about what happened, when you come back"
            Toggle { on: Settings.awayRecap; label: "While you were away"; onToggled: Settings.set("awayRecap", !Settings.awayRecap) }
        }
        SettingsRow {
            key: "notifPrivateSenders"
            label: "People kept private"
            detail: Settings.notifPrivateSenders.trim() ? Settings.notifPrivateSenders.trim().split(/\s*[,\n]\s*/).filter(x => x).join(", ") : "Right-click a message to keep its sender private"
        }
        SettingsRow {
            label: "Try it"
            detail: "Sends one, the way they appear now"
            Button { height: Theme.sp(30); size: Theme.tSub; text: "Send a sample"; onClicked: Quickshell.execDetached(["notify-send", "-a", "kuwai", "Sample notification", "This is how one looks"]) }
        }
    }
}
