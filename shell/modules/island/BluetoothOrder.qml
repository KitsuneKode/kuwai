import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/outputs.mjs" as O

Column {
    id: order
    property var rows: []
    property string playing: ""
    property real now: Date.now()
    visible: rows.length > 1
    spacing: Theme.s3

    SettingsGroup {
        title: "When two Bluetooth devices are connected"
        Repeater {
            model: SettledModel { source: order.rows; objectProp: "name" }
            SettingsRow {
                id: row
                required property var modelData
                readonly property int place: order.rows.findIndex(r => r.name === modelData.name)
                readonly property bool last: place === order.rows.length - 1
                label: modelData.title
                detail: (place === 0 ? "Plays first" : "Number " + (place + 1)) + " · " + O.status(modelData, order.playing, order.now)
                Button {
                    id: up
                    kind: "quiet"; glyph: "arrow-up"
                    label: "Let " + row.modelData.title + " play before " + (order.rows[row.place - 1] || row.modelData).title
                    enabled: row.place > 0
                    onClicked: {
                        const hand = activeFocus && row.place === 1;
                        Outputs.moveBluetooth(row.modelData.name, -1);
                        if (hand) down.forceActiveFocus();
                    }
                }
                Button {
                    id: down
                    kind: "quiet"; glyph: "arrow-down"
                    label: "Let " + (order.rows[row.place + 1] || row.modelData).title + " play before " + row.modelData.title
                    enabled: !row.last
                    onClicked: {
                        const hand = activeFocus && row.place === order.rows.length - 2;
                        Outputs.moveBluetooth(row.modelData.name, 1);
                        if (hand) up.forceActiveFocus();
                    }
                }
            }
        }
    }
    Label {
        x: Theme.s3 + 2; width: parent.width - x * 2
        wrapMode: Text.Wrap
        text: "Sound goes to the higher one when it connects. Pick another while both are here and that one keeps the sound until it disconnects. During a call, you're asked first."
        size: Theme.tFootnote
        color: Theme.textTertiary
    }
}
