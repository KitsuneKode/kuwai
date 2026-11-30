import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/outputs.mjs" as O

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
            detail: page.playingRow ? O.playingDetail(page.route) : "Plug in or connect something to hear sound"
            Chip { visible: !!page.playingRow; text: page.route.eqLine || "EQ off"; tone: page.route.eqOn ? Theme.green : Theme.textSecondary }
        }
        SettingsRow {
            visible: !!page.playingRow && !!page.route.stopped && Outputs.presets.length > 0
            label: "EQ isn't running"
            detail: Outputs.report.unit ? "Your EQ presets come back when it starts" : "Start EasyEffects to use your EQ presets"
            Button { visible: !!Outputs.report.unit; kind: "secondary"; height: Theme.sp(30); size: Theme.tSub; text: "Start EQ"; onClicked: Outputs.startEq() }
        }
    }

    SettingsGroup {
        title: "Outputs, best first"
        visible: page.rows.length > 0
        Repeater {
            model: SettledModel { source: page.rows; objectProp: "name" }
            SoundOutputRow {
                required property var modelData
                item: modelData
                count: page.rows.length
                playing: Outputs.playing
                route: page.route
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
