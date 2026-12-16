import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services

Column {
    id: dpCol
    spacing: 18
    readonly property var screens: Display.screenConfigs
    readonly property bool read: Display.screenConfigsRead
    function load() { Display.loadScreenConfigs(); }
    Component.onCompleted: load()
    function set(name, field, value, prevValue) {
        Display.applyScreenChange(name, field, value, prevValue);
    }
    function scales(cur) {
        const std = [1, 1.25, 1.5, 2];
        const r = Math.round(cur * 100) / 100;
        return (std.some(v => Math.abs(v - cur) < 0.01) ? std : std.concat([r]).sort((a, b) => a - b))
            .map(v => ({ id: String(v), label: v + "×" }));
    }
    Label {
        width: parent.width
        wrapMode: Text.Wrap
        visible: dpCol.screens.length === 0 && !dpCol.read
        text: "Reading your screens…"
        size: Theme.tSub; color: Theme.textTertiary
    }
    Notice {
        visible: dpCol.screens.length === 0 && dpCol.read
        icon: "warning"
        title: "Couldn't read your screens"
        detail: ""
        action: "Try again"
        onActed: { Display.screenConfigsRead = false; dpCol.load(); }
    }
    Repeater {
        model: dpCol.screens
        SettingsGroup {
            id: scrGroup
            required property var modelData
            title: modelData.description ? modelData.description + " · " + modelData.name : modelData.name
            SettingsRow {
                label: "Scale"
                detail: scrGroup.modelData.size + " pixels"
                Segmented {
                    readonly property var opts: dpCol.scales(scrGroup.modelData.scale)
                    options: opts
                    current: String((opts.find(o => Math.abs(Number(o.id) - scrGroup.modelData.scale) < 0.01) || opts[0] || { id: "" }).id)
                    onPicked: id => dpCol.set(scrGroup.modelData.name, "scale", id, scrGroup.modelData.scale)
                }
            }
            SettingsRow {
                visible: scrGroup.modelData.rates.length > 1 && scrGroup.modelData.rates.length <= 4
                label: "Refresh rate"
                Segmented {
                    options: scrGroup.modelData.rates.map(r => ({ id: String(r), label: r + " Hz" }))
                    current: String(scrGroup.modelData.rate)
                    onPicked: id => dpCol.set(scrGroup.modelData.name, "rate", id, scrGroup.modelData.rate)
                }
            }
            SettingsRow {
                visible: scrGroup.modelData.rates.length > 4
                label: "Refresh rate"
                detail: scrGroup.modelData.rate + " Hz"
                Flow {
                    width: Math.min(Theme.sp(260), dpCol.width * 0.56)
                    spacing: Theme.s1
                    Repeater {
                        model: scrGroup.modelData.rates
                        delegate: Button {
                            required property var modelData
                            readonly property bool on: Number(modelData) === Number(scrGroup.modelData.rate)
                            height: Theme.sp(28)
                            size: Theme.tFootnote
                            kind: on ? "primary" : "quiet"
                            text: modelData + " Hz"
                            onClicked: dpCol.set(scrGroup.modelData.name, "rate", modelData, scrGroup.modelData.rate)
                        }
                    }
                }
            }
            SettingsRow {
                visible: scrGroup.modelData.changed
                label: "Changed here"
                detail: "Differs from the saved layout"
                Button { height: Theme.sp(30); size: Theme.tSub; text: "Use saved"; onClicked: dpCol.set(scrGroup.modelData.name, "reset", "", "") }
            }
        }
    }
}
