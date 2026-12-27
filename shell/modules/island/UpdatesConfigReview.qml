import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services

Card {
    visible: Updates.pacnew.length > 0 && !Updates.running
    Row {
        width: parent.width
        spacing: Theme.s2
        Icon { anchors.verticalCenter: parent.verticalCenter; name: "file-text"; size: Theme.glyphS; color: Theme.textSecondary }
        Column {
            width: parent.width - 30
            spacing: 2
            Label { width: parent.width; wrapMode: Text.Wrap; text: Updates.pacnew.length === 1 ? "1 config file from an update" : Updates.pacnew.length + " config files from updates"; size: Theme.tCallout; weight: Theme.wSemibold }
            Label { width: parent.width; wrapMode: Text.Wrap; text: "New config defaults (.pacnew) wait beside yours until reviewed."; size: Theme.tFootnote; color: Theme.textTertiary }
        }
    }
    Repeater {
        model: Updates.pacnew
        Item {
            id: row
            required property var modelData
            readonly property string choice: Updates.pacnewChoice[modelData.path] || ""
            width: parent.width
            height: Math.max(info.implicitHeight, choices.height) + Theme.s3
            Column {
                id: info
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - choices.width - 12
                spacing: 2
                Flow {
                    width: parent.width
                    spacing: Theme.s2
                    Label { width: Math.min(implicitWidth, parent.width); wrapMode: Text.Wrap; text: row.modelData.name; size: Theme.tSub; weight: Theme.wMedium; font.family: Theme.fontMono || Theme.fontText }
                    Chip {
                        text: ({ keep: "keep yours", take: "use new", review: "look first" })[row.modelData.rec] || row.modelData.rec
                        tone: row.modelData.rec === "review" ? Theme.orange : Theme.textSecondary
                    }
                }
                Label { width: parent.width; wrapMode: Text.Wrap; text: row.modelData.why; size: Theme.tFootnote; color: Theme.textSecondary }
                Label {
                    visible: (row.modelData.gone || []).length > 0
                    width: parent.width; wrapMode: Text.Wrap
                    text: "New default drops: " + (row.modelData.gone || []).join(", ")
                    size: Theme.tFootnote; color: Theme.textTertiary
                }
                Label {
                    visible: (row.modelData.added || []).length > 0
                    width: parent.width; wrapMode: Text.Wrap
                    text: "Adds: " + (row.modelData.added || []).join(", ")
                    size: Theme.tFootnote; color: Theme.textTertiary
                }
                Label {
                    visible: !row.modelData.readable
                    width: parent.width; wrapMode: Text.Wrap
                    text: "You need administrator access to compare these files."
                    size: Theme.tFootnote; color: Theme.textTertiary
                }
            }
            Segmented {
                id: choices
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                options: [{ id: "keep", label: "Keep mine" }, { id: "take", label: "Use new" }]
                current: row.choice
                onPicked: id => Updates.choosePacnew(row.modelData.path, id)
                Accessible.name: "Config file " + row.modelData.name
            }
        }
    }
    Row {
        width: parent.width
        spacing: 10
        Button {
            id: applyChoices
            kind: "secondary"
            text: Updates.pacnewBusy ? "Applying…" : "Apply " + Updates.pacnewChosen + (Updates.pacnewChosen === 1 ? " choice" : " choices")
            enabled: Updates.pacnewChosen > 0 && !Updates.pacnewBusy && !Updates.helperStale && !Updates.pacLocked
            onClicked: Updates.applyPacnew()
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - applyChoices.width - parent.spacing; wrapMode: Text.Wrap
            text: Updates.pacLocked ? Updates.safety.lockLine : Updates.helperStale ? "Set up the signed package installer first." : Updates.pacnewResult || "Using the new file saves a backup of yours first."
            size: Theme.tFootnote; color: Updates.pacnewResult ? Theme.textSecondary : Theme.textTertiary
        }
    }
}
