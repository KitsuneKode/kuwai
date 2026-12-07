import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services

Card {
    id: fw
    readonly property var list: Updates.firmware
    readonly property bool canApply: !Updates.unplugged && Updates.firmwareBusy === "" && !Updates.running
    visible: list.length > 0 || Updates.firmwareNote !== ""
    Accessible.role: Accessible.Grouping
    Accessible.name: "Firmware"

    Item {
        width: parent.width
        height: Math.max(Theme.sp(34), fwHead.implicitHeight)
        Icon { id: fwIcon; anchors.verticalCenter: parent.verticalCenter; name: "cpu"; size: Theme.sp(Theme.glyphM); color: Theme.accent }
        Column {
            id: fwHead
            x: Math.max(Theme.s5 + Theme.s2, fwIcon.width + Theme.s3)
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - x
            spacing: 1
            Label {
                width: parent.width
                elide: Text.ElideRight
                text: fw.list.length ? "Firmware · " + fw.list.length + (fw.list.length === 1 ? " update" : " updates") : "Firmware"
                size: Theme.tCallout
                weight: Theme.wSemibold
            }
            Label {
                width: parent.width
                wrapMode: Text.Wrap
                text: Updates.unplugged ? "Plug in to install firmware" : "Installed on its own, apart from your packages"
                size: Theme.tFootnote
                color: Updates.unplugged ? Theme.orange : Theme.textTertiary
            }
        }
    }

    Repeater {
        model: fw.list
        Item {
            id: fwRow
            required property var modelData
            required property int index
            readonly property bool busy: Updates.firmwareBusy === modelData.id
            readonly property var split: Updates.versionSplit(modelData.current, modelData.next)
            width: parent.width
            height: Math.max(Theme.sp(44), fwWords.implicitHeight + Theme.s2)
            Accessible.role: Accessible.ListItem
            Accessible.name: fwRow.modelData.name + ", " + (fwRow.modelData.current || "unknown") + " to " + fwRow.modelData.next
                + (fwRow.modelData.needsReboot ? ", restart needed" : "")
            Rectangle { visible: fwRow.index > 0; width: parent.width; height: 1; color: Theme.cardEdge }
            Icon {
                id: fwMark
                width: Theme.sp(18)
                anchors.verticalCenter: parent.verticalCenter
                name: "circuitry"
                size: Theme.sp(Theme.glyphS)
                color: Theme.textSecondary
            }
            Column {
                id: fwWords
                x: fwMark.width + Theme.s3
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - x - (reboot.visible ? reboot.width + Theme.s2 : 0) - apply.width - Theme.s3
                spacing: 1
                Label {
                    id: fwName
                    width: parent.width
                    elide: Text.ElideRight
                    text: fwRow.modelData.name
                    size: Theme.tBody
                    weight: Theme.wMedium
                    HoverHandler { id: nameHover }
                    Tip { text: fwRow.modelData.name; shown: nameHover.hovered && fwName.truncated; below: true }
                }
                Row {
                    width: parent.width
                    clip: true
                    Label { visible: fwRow.modelData.current !== ""; text: fwRow.modelData.current + "  →  "; size: Theme.tFootnote; color: Theme.textTertiary; tabular: true }
                    Label { text: fwRow.split[0]; size: Theme.tFootnote; color: Theme.textSecondary; tabular: true }
                    Label { text: fwRow.split[1]; size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.accentText; tabular: true }
                }
            }
            Chip {
                id: reboot
                anchors { right: apply.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                visible: fwRow.modelData.needsReboot
                text: "Restart needed"
                icon: "arrow-counter-clockwise"
                tone: Theme.accent
            }
            Button {
                id: apply
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: fwRow.busy ? "Updating…" : "Update"
                enabled: fw.canApply
                label: "Update the firmware for " + fwRow.modelData.name
                onClicked: Updates.updateFirmware(fwRow.modelData.id)
            }
        }
    }

    Item {
        visible: Updates.firmwareNote !== ""
        width: parent.width
        height: Math.max(Theme.sp(28), noteLine.implicitHeight, restartFw.visible ? restartFw.height : 0)
        Icon {
            id: noteMark
            anchors.verticalCenter: parent.verticalCenter
            name: Updates.firmwareFailed ? "warning" : Updates.firmwareRestart ? "arrow-counter-clockwise" : "check"
            size: Theme.sp(Theme.glyphS)
            color: Updates.firmwareFailed ? Theme.orange : Updates.firmwareRestart ? Theme.accent : Theme.green
        }
        Label {
            id: noteLine
            x: noteMark.width + Theme.s2
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - x - (restartFw.visible ? restartFw.width + Theme.s3 : 0)
            wrapMode: Text.Wrap
            text: Updates.firmwareNote
            size: Theme.tFootnote
            color: Updates.firmwareFailed ? Theme.orange : Theme.textSecondary
        }
        Button {
            id: restartFw
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            visible: Updates.firmwareRestart
            kind: "quiet"
            text: "Restart"
            onClicked: Updates.restart()
        }
    }
}
