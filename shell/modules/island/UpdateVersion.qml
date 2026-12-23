import QtQuick
import qs.config
import qs.components
import qs.services

Flow {
    id: version
    property string from
    property string to
    readonly property var split: Updates.versionSplit(from, to)
    spacing: 0
    Label { text: version.from; size: Theme.tFootnote; color: Theme.textTertiary; tabular: true }
    Row {
        Label { text: "  →  "; size: Theme.tFootnote; color: Theme.textTertiary }
        Label { text: version.split[0]; size: Theme.tFootnote; color: Theme.textSecondary; tabular: true }
        Label { text: version.split[1]; size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.accentText; tabular: true }
    }
}
