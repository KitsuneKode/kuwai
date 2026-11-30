import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services

Column {
    id: page
    spacing: Theme.s4 + 2

    readonly property var rows: Outputs.rows
    readonly property var route: Outputs.route
    readonly property var playingRow: rows.find(r => r.name === Outputs.playing) || null
    property string open: Outputs.openRow

    Component.onCompleted: Outputs.refresh()

    SettingsGroup {
        title: "Playing now"
        SettingsRow {
            label: page.playingRow ? page.playingRow.title : "Nothing to play on"
            detail: page.playingRow ? [page.playingRow.detail, page.route.codec].filter(x => x).join(" · ") : "Plug in or connect something to hear sound"
            Chip { visible: !!page.playingRow; text: page.route.eqOn ? page.route.eq + " EQ" : "No EQ"; tone: page.route.eqOn ? Theme.green : Theme.textSecondary }
        }
    }

    SettingsGroup {
        title: "Outputs, best first"
        visible: page.rows.length > 0
        Repeater {
            model: ScriptModel { values: page.rows; objectProp: "name" }
            SoundOutputRow {
                required property var modelData
                item: modelData
                count: page.rows.length
                playing: Outputs.playing
                presets: Outputs.presets
                now: Outputs.now
                open: page.open === modelData.name
                onToggled: page.open = page.open === modelData.name ? "" : modelData.name
            }
        }
    }
    Label {
        visible: page.rows.length > 0
        x: Theme.s3 + 2; width: parent.width - x * 2
        wrapMode: Text.Wrap
        text: "When the output playing goes away, the next one here that's connected plays. Something new never takes the sound without asking."
        size: Theme.tFootnote
        color: Theme.textTertiary
    }

    SettingsGroup {
        title: "New devices"
        SettingsRow {
            key: "soundSafeLevel"
            label: "First volume"
            detail: "Where something new starts the first time it appears, so headphones never start loud"
            Segmented {
                options: [20, 30, 40, 50].map(n => ({ id: String(n), label: n + " %" }))
                current: String(Settings.soundSafeLevel)
                onPicked: id => Settings.set("soundSafeLevel", Number(id))
            }
        }
    }
}
