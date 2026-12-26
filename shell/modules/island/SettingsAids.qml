import QtQuick
import qs.config
import qs.components
import qs.services

SettingsGroup {
    title: "Reader and magnifier"
    Component.onCompleted: ScreenReader.look()
    SettingsRow {
        label: "Screen reader"
        detail: ScreenReader.missing ? "Orca reads the screen aloud. It isn't installed yet: it needs orca and espeak-ng"
            : ScreenReader.failed ? "Orca didn't start. Run orca in a terminal to see why"
            : "Orca reads the screen aloud, now and after every login. Super+F5 anywhere"
        Toggle {
            visible: !ScreenReader.missing
            enabled: !ScreenReader.busy && ScreenReader.found !== ""
            on: ScreenReader.on
            label: "Screen reader"
            onToggled: ScreenReader.turn(!ScreenReader.on)
        }
        RaisedButton {
            visible: ScreenReader.missing
            kind: "secondary"
            text: "Install"
            Accessible.name: "Install the screen reader"
            onClicked: { Island.prefill = "+ orca"; Island.open("launcher", Island.screen, "key"); }
        }
    }
    SettingsRow {
        label: "Magnifier"
        detail: "Enlarges the screen around the pointer. Super+Alt+= and Super+Alt+- anywhere"
        Segmented {
            label: "Magnifier"
            options: [{ id: "1", label: "Off" }, { id: "1.5", label: "1.5×" }, { id: "2", label: "2×" }, { id: "3", label: "3×" }, { id: "5", label: "5×" }]
            current: String(ScreenReader.times)
            onPicked: id => ScreenReader.magnify(id)
        }
    }
}
