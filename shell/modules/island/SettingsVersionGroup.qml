import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services

SettingsGroup {
    title: "kuwai"
    visible: !!Versions.now
    Component.onCompleted: Versions.read()
    SettingsRow {
        label: "Version"
        detail: Versions.when(Versions.now) ? "From " + Versions.when(Versions.now) : ""
        Label { text: Versions.now ? Versions.now.version : ""; size: Theme.tBody; color: Theme.textSecondary }
    }
    SettingsRow {
        visible: !!Versions.other
        label: Versions.newer ? "Newer version" : "Previous version"
        detail: Versions.failed ? "Couldn’t change the version. Nothing changed"
            : Versions.switching ? "Changing. The desktop restarts in a moment"
            : (Versions.when(Versions.other) ? "From " + Versions.when(Versions.other) + ". " : "") + "Your settings, windows and files stay"
        HoldPill {
            enabled: !Versions.switching
            size: Theme.tSub
            text: Versions.newer ? "Hold to return to it" : "Hold to go back"
            fillTone: Theme.accentFill
            onConfirmed: { Versions.change(); rearm(); }
        }
    }
}
