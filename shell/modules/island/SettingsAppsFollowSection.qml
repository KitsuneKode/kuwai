import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/appSync.mjs" as AppSync

Column {
    id: section
    width: parent ? parent.width : Theme.panelM
    spacing: Theme.s2

    readonly property var apps: AppSync.visibleApps(Look.apps)
    readonly property string restartText: Look.restartNotice || AppSync.restartLine(section.apps)

    Component.onCompleted: {
        if (!Look.appsLoaded) Look.refreshApps();
    }

    SettingsGroup {
        title: "Apps that follow"
        SettingsRow {
            visible: !Look.appsLoaded && section.apps.length === 0
            label: "Checking installed apps…"
            detail: "Supported terminals, editors and apps appear here"
        }
        SettingsRow {
            visible: Look.appsLoaded && section.apps.length === 0
            label: "No supported apps found"
            detail: "Install a supported terminal, editor or app to sync it here"
        }
        Repeater {
            model: section.apps.length
            delegate: SettingsRow {
                id: entry
                required property int index
                readonly property var app: section.apps[index] || ({ id: "", name: "", enabled: false, follows: [] })
                first: index === 0
                label: entry.app.name
                detail: AppSync.rowDetail(entry.app)
                Toggle {
                    label: entry.app.name
                    on: entry.app.enabled
                    onToggled: Look.setAppFollow(entry.app.id, !entry.app.enabled)
                }
            }
        }
    }

    Label {
        visible: section.restartText !== ""
        width: section.width - Theme.s4
        x: Theme.s2
        wrapMode: Text.Wrap
        text: section.restartText
        size: Theme.tFootnote
        color: Theme.textTertiary
    }
}
