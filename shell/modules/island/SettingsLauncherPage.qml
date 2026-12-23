import QtQuick
import qs.config
import qs.components
import qs.services

Column {
    spacing: 18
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
        SettingsRow {
            key: "launcherPins"
            label: "Pinned apps"
            detail: Settings.launcherPins.length ? Settings.launcherPins.length + " pinned. Unpin one from its Actions" : "Pin an app from its Actions in the launcher"
        }
        SettingsRow {
            key: "launcherAliases"
            label: "Short names"
            detail: Settings.launcherAliases.length ? Settings.launcherAliases.length + " in use. Change one from its Actions" : "Name a result from its Actions in the launcher"
        }
    }
    SettingsGroup {
        title: "Clipboard"
        SettingsRow {
            key: "clipPinsFirst"
            label: "Pinned first"; detail: Settings.clipPinsFirst ? "" : "Pins sit in time order"
            Toggle { on: Settings.clipPinsFirst; label: "Pinned first"; onToggled: Settings.set("clipPinsFirst", !Settings.clipPinsFirst) }
        }
        SettingsRow { label: "Clipboard filters"; detail: "Type @pin, @image, @link, @code or @today in the clipboard" }
    }
}
