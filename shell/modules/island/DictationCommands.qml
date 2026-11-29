import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services

SettingsGroup {
    id: group
    title: "Voice commands"
    Component.onCompleted: VoiceCommands.load()

    SettingsRow {
        label: "Say a command"
        detail: VoiceCommands.failed
            ? VoiceCommands.problem
            : "Hold F10, say it, let go: it is done in the window you were in. Closing and quitting ask first; a tap of F10 answers"
        Button {
            height: Theme.sp(30); size: Theme.tSub
            text: "All commands"
            enabled: VoiceCommands.groups.length > 0
            onClicked: Island.open("commands", "", "key")
        }
    }
    SettingsRow {
        visible: VoiceCommands.state === "loading"
        label: "Reading what you can say…"
    }
    Repeater {
        model: VoiceCommands.groups
        SettingsRow {
            required property var modelData
            label: modelData.area
            detail: VoiceCommands.examples(modelData)
        }
    }
    SettingsRow {
        visible: VoiceCommands.groups.length > 0
        label: "Not heard right?"
        detail: "When a command isn't caught, the island offers the nearest one; tap F10 to do it, and next time those words mean it"
    }
}
