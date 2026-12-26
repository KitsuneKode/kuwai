import QtQuick
import qs.components
import qs.components.ui
import qs.services
import "../../services/startup.mjs" as S

SettingsGroup {
    title: "Starts when you log in"
    Component.onCompleted: Startup.look()

    SettingsRow {
        label: "What starts by itself"
        detail: Startup.refused || (Startup.ready ? S.total(Startup.items) : Startup.failed ? "Couldn't read the list. Open this page again to retry." : "Looking…")
    }
    Repeater {
        model: Startup.items.length
        delegate: SettingsRow {
            id: entry
            required property int index
            readonly property var item: Startup.items[index] || ({ id: "", name: "", about: "", on: false, running: false, once: false, bytes: 0 })
            label: entry.item.name
            detail: S.detail(entry.item)
            Toggle {
                label: "Start " + entry.item.name + " when you log in"
                on: entry.item.on
                onToggled: Startup.turn(entry.item.id, !entry.item.on)
            }
        }
    }
}
