import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services

Card {
    visible: Updates.pacnew.length > 0 && !Updates.running
    Row {
        width: parent.width
        spacing: 8
        Icon { anchors.verticalCenter: parent.verticalCenter; name: "file-text"; size: Theme.glyphS; color: Theme.textSecondary }
        Column {
            width: parent.width - 30
            spacing: 2
            Label { text: Updates.pacnew.length === 1 ? "1 config file from an update" : Updates.pacnew.length + " config files from updates"; size: Theme.tCallout; weight: Theme.wSemibold }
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
            height: Math.max(info.implicitHeight, choices.height) + 12
            Column {
                id: info
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - choices.width - 12
                spacing: 2
                Row {
                    spacing: 6
                    Label { text: row.modelData.name; size: Theme.tSub; weight: Theme.wMedium; font.family: Theme.fontMono || Theme.fontText }
                    Chip {
                        anchors.verticalCenter: parent.verticalCenter
                        height: 18
                        text: ({ keep: "keep yours", take: "use new", review: "look first" })[row.modelData.rec] || row.modelData.rec
                        tone: row.modelData.rec === "review" ? Theme.orange : Theme.textSecondary
                    }
                }
                Label { width: parent.width; wrapMode: Text.Wrap; text: row.modelData.why; size: Theme.tFootnote; color: Theme.textSecondary }
                Label {
                    visible: (row.modelData.gone || []).length > 0
                    width: parent.width; elide: Text.ElideRight
                    text: "New default drops: " + (row.modelData.gone || []).join(", ")
                    size: Theme.tFootnote; color: Theme.textTertiary
                }
                Label {
                    visible: (row.modelData.added || []).length > 0
                    width: parent.width; elide: Text.ElideRight
                    text: "Adds: " + (row.modelData.added || []).join(", ")
                    size: Theme.tFootnote; color: Theme.textTertiary
                }
                Label {
                    visible: !row.modelData.readable
                    width: parent.width; wrapMode: Text.Wrap
                    text: "See it: sudo diff /etc/" + row.modelData.name + "{,.pacnew}"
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
            primary: true
            text: Updates.pacnewBusy ? "Applying…" : "Apply " + Updates.pacnewChosen + (Updates.pacnewChosen === 1 ? " choice" : " choices")
            enabled: Updates.pacnewChosen > 0 && !Updates.pacnewBusy
            onClicked: Updates.applyPacnew()
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - applyChoices.width - parent.spacing; wrapMode: Text.Wrap
            text: Updates.pacnewResult || "Use new keeps a backup of your file first; system permission files are checked before saving."
            size: Theme.tFootnote; color: Updates.pacnewResult ? Theme.textSecondary : Theme.textTertiary
        }
    }
}
