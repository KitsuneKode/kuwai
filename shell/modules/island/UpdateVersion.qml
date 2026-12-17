import QtQuick
import qs.config
import qs.components
import qs.services

Row {
    property string from
    property string to
    readonly property var split: Updates.versionSplit(from, to)
    spacing: 0
    Label { text: parent.from; size: Theme.tFootnote; color: Theme.textTertiary; tabular: true }
    Label { text: "  →  "; size: Theme.tFootnote; color: Theme.textTertiary }
    Label { text: parent.split[0]; size: Theme.tFootnote; color: Theme.textSecondary; tabular: true }
    Label { text: parent.split[1]; size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.accentText; tabular: true }
}
