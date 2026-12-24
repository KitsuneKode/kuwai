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
    readonly property var playingRow: rows.find(r => r.present && r.name === Outputs.playing) || null
    readonly property var callState: Outputs.callState
    readonly property string rateMode: Outputs.clock && Outputs.clock.mode ? Outputs.clock.mode : "smooth"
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
            visible: !!page.playingRow && !!page.callState && page.callState.kind === "degraded"
            label: page.callState ? page.callState.title : ""
            detail: page.callState ? page.callState.detail : ""
            Button {
                kind: "secondary"; height: Theme.sp(30); size: Theme.tSub
                text: "Restore stereo"
                onClicked: if (page.playingRow) Outputs.restoreStereo(page.playingRow.name, page.callState && page.callState.goodMic ? page.callState.goodMic.name : "")
            }
        }
        SettingsRow {
            visible: !!page.playingRow && !!page.route.stopped && Outputs.presets.length > 0
            label: "EQ isn't running"
            detail: Outputs.report.unit ? "Your EQ presets come back when it starts" : "Start EasyEffects to use your EQ presets"
            Button { visible: !!Outputs.report.unit; kind: "secondary"; height: Theme.sp(30); size: Theme.tSub; text: "Start EQ"; onClicked: Outputs.startEq() }
        }
    }

    SettingsGroup {
        title: "Outputs in fallback order"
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
        text: "If an output disconnects, the first available one plays. Choose Always to switch back when it reconnects."
        size: Theme.tFootnote
        color: Theme.textTertiary
    }

    BluetoothOrder {
        width: parent.width
        rows: page.rows.filter(r => r.kind === "bluetooth")
        playing: Outputs.playing
        now: Outputs.now
    }

    SettingsGroup {
        title: "Calls & DAC"
        SettingsRow {
            label: "Keep Bluetooth stereo on calls"
            detail: Outputs.btAutoswitch === false
                ? "Using your desk or built-in mic instead of low-quality headset mode"
                : "Allow calls to switch Bluetooth headphones into hands-free mode"
            Toggle {
                label: "Keep Bluetooth stereo on calls"
                on: Outputs.btAutoswitch === false
                onToggled: Outputs.setBtAutoswitch(Outputs.btAutoswitch === false)
            }
        }
        SettingsRow {
            label: "Sample rate"
            detail: O.rateModeInfo(page.rateMode).detail
            Segmented {
                label: "Sample rate"
                options: O.rateModeChoices()
                current: page.rateMode
                onPicked: id => Outputs.setRateMode(id)
            }
        }
    }

    SettingsGroup {
        title: "New devices & hearing"
        SettingsRow {
            key: "soundSafeLevel"
            label: "First volume"
            detail: "So headphones never start loud"
            Segmented {
                options: [20, 30, 40, 50].map(n => ({ id: String(n), label: n + " %" }))
                current: String(Settings.soundSafeLevel)
                onPicked: id => Settings.set("soundSafeLevel", Number(id))
            }
        }
        SettingsRow {
            key: "soundListeningSummary"
            label: "Listening summary"
            detail: "Tracks listening time on headphones, earbuds and hearing aids only; never nags"
            Toggle {
                label: "Listening summary"
                on: Settings.soundListeningSummary
                onToggled: Settings.set("soundListeningSummary", !Settings.soundListeningSummary)
            }
        }
        SettingsRow {
            visible: Settings.soundListeningSummary
            label: AudioGuard.summaryInfo.headline
            detail: AudioGuard.summaryInfo.detail
            Button {
                visible: AudioGuard.summaryInfo.weekMinutes > 0
                kind: "secondary"; height: Theme.sp(30); size: Theme.tSub
                text: "Clear"
                onClicked: AudioGuard.clearSummary()
            }
        }
    }
}
