import QtQuick
import qs.config
import qs.components
import "../../../services/announce.mjs" as Said
import qs.components.ui as Ui

Rectangle {
    id: root

    property var request: ({})
    property bool online: false
    signal decided(string decision)

    readonly property string kind: request.kind || "command"
    readonly property string verb: kind === "command" ? "Run" : kind === "write" ? "Save" : kind === "read" ? "Read" : kind === "network" ? "Go online" : kind === "memory" ? "Remember" : kind === "page" ? "Read" : "Open"

    implicitHeight: col.implicitHeight + 24
    readonly property string asks: visible ? Said.sentence([question.text, root.request.detail]) : ""
    onAsksChanged: if (asks) Announce.say(asks, { key: "asks", wait: Theme.settleMs })
    radius: Theme.r3
    color: Theme.wash(1)
    border.width: 1
    border.color: Theme.edge(1)

    Column {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 12
        spacing: 10

        Row {
            spacing: 8
            Icon {
                name: root.kind === "command" ? "terminal-window" : root.kind === "launch" ? "app-window"
                    : root.kind === "write" || root.kind === "read" ? "file-text" : root.kind === "network" || root.kind === "page" ? "globe" : root.kind === "memory" ? "brain" : "link"
                size: Theme.sp(Theme.tCallout)
                color: Theme.accent
                anchors.verticalCenter: parent.verticalCenter
            }
            Label {
                id: question
                text: root.kind === "command" ? "Run this command?"
                    : root.kind === "write" ? (root.request.summary || "Change a file") + "?"
                    : root.kind === "launch" ? (root.request.summary || "Open an app") + "?"
                    : root.kind === "network" ? "It read your files. Go online now?"
                    : root.kind === "page" ? "Let it read this page?"
                    : root.kind === "memory" ? "Remember this in every chat?"
                    : "Open this link?"
                size: Theme.tBody
                weight: Theme.wSemibold
                color: Theme.textPrimary
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        Rectangle {
            visible: root.kind !== "launch"
            width: parent.width
            implicitHeight: detail.implicitHeight + 16
            radius: Theme.innerRadius(root.radius, 4)
            color: Theme.well(0.30)

            TextEdit {
                id: detail
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                text: root.request.detail || ""
                readOnly: true
                selectByMouse: true
                selectionColor: Qt.alpha(Theme.accent, 0.5)
                wrapMode: TextEdit.WrapAnywhere
                color: Theme.textPrimary
                font.family: Theme.fontMono
                font.pixelSize: Theme.sp(Theme.tFootnote)
            }
        }

        Item {
            width: parent.width
            height: Math.max(34, btnRow.height)

            Label {
                text: root.online ? (root.kind === "write" ? "Your own files aren't touched." : "It runs in this chat's folder, away from your files.")
                    : root.kind === "write" ? "Only this file changes." : "It runs as you, in your home folder."
                visible: root.kind === "command" || root.kind === "write"
                size: Theme.tSub
                color: Theme.textTertiary
                anchors.left: parent.left
                anchors.right: btnRow.left
                anchors.rightMargin: 12
                elide: Text.ElideRight
                anchors.verticalCenter: parent.verticalCenter
            }

            Row {
                id: btnRow
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Ui.Button {
                    kind: "secondary"
                    text: "Don't " + root.verb.toLowerCase()
                    onClicked: root.decided("decline")
                }
                Ui.Button {
                    kind: "primary"
                    text: root.verb
                    onClicked: root.decided("accept")
                }
            }
        }

        Row {
            anchors.right: parent.right
            spacing: 4
            KeyCap { text: "Esc"; size: Theme.tCaption }
            Label { text: "don't"; size: Theme.tFootnote; color: Theme.textTertiary; anchors.verticalCenter: parent.verticalCenter }
            Item { width: 8; height: 1 }
            KeyCap { text: "Ctrl"; size: Theme.tCaption }
            KeyCap { text: "↵"; size: Theme.tCaption }
            Label { text: root.verb.toLowerCase(); size: Theme.tFootnote; color: Theme.textTertiary; anchors.verticalCenter: parent.verticalCenter }
        }
    }
}
