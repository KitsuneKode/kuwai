import QtQuick
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services

FocusScope {
    id: cv
    property real maxHeight: 400
    property bool hiddenOpen: false
    readonly property bool hiddenShown: Computers.hiddenOnes.length > 0 && (hiddenOpen || Computers.shown.length === 0)
    readonly property bool loading: !Computers.ready && !Computers.failed
    readonly property bool none: Computers.ready && Computers.list.length === 0
    implicitWidth: parent ? parent.width : Theme.panelM
    implicitHeight: Math.min(maxHeight, col.implicitHeight)
    height: implicitHeight
    Accessible.role: Accessible.Grouping
    Accessible.name: "Computers"

    Component.onCompleted: Computers.enter()
    Component.onDestruction: Computers.leave()

    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: col.implicitHeight
        clip: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
            id: col
            width: flick.width
            spacing: Theme.s3

            SkeletonRows { visible: cv.loading; width: parent.width; count: 3 }
            Ui.Notice {
                visible: Computers.failed
                icon: "warning"
                title: "Couldn’t read your computers"
                detail: "Your SSH settings are unchanged."
                action: "Read again"
                onActed: Computers.refresh()
            }
            Ui.EmptyState {
                visible: cv.none && !Computers.failed
                topPadding: Theme.s5; bottomPadding: Theme.s5
                icon: "desktop-tower"
                title: "No computers yet"
                body: "Add a Host to your SSH config and it shows up here, with a terminal that survives a dropped connection."
            }
            Ui.Card {
                visible: Computers.shown.length > 0
                flush: true
                Repeater {
                    model: Computers.shown
                    ComputerRow { required property var modelData; computer: modelData }
                }
            }
            Label {
                visible: Computers.list.length > 0
                x: Theme.rowInset
                width: parent.width - Theme.rowInset * 2
                wrapMode: Text.Wrap
                text: Computers.shown.length ? "Drop a file on the notch to send it to one of these. The names come from your SSH config."
                    : "Every computer in your SSH config is hidden here."
                size: Theme.tFootnote; color: Theme.textTertiary
            }
            Ui.Button {
                visible: Computers.hiddenOnes.length > 0 && Computers.shown.length > 0
                kind: "quiet"
                text: cv.hiddenOpen ? "Close hidden" : Computers.hiddenOnes.length + " hidden"
                onClicked: cv.hiddenOpen = !cv.hiddenOpen
            }
            Ui.Card {
                visible: cv.hiddenShown
                flush: true
                Repeater {
                    model: cv.hiddenShown ? Computers.hiddenOnes : []
                    ComputerRow { required property var modelData; computer: modelData }
                }
            }
        }
    }
    ScrollFade { flickable: flick }
    ScrollHint { flickable: flick; inside: true }
}
