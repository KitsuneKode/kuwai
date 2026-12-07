import QtQuick
import qs.config
import qs.components
import qs.services

FocusScope {
    id: rf
    property var files: []
    property int current: 0
    property bool keyboard: false
    property Item lit: null
    signal picked(int index)
    activeFocusOnTab: true
    Accessible.role: Accessible.List
    Accessible.name: "Changed files"
    property ListKeys keys: ListKeys {
        count: rf.files.length
        current: rf.current
        activate: false
        onMoved: i => { rf.keyboard = true; rf.picked(i); }
    }
    Keys.onPressed: e => {
        Island.noteKey();
        if (rf.keys.handle(e)) e.accepted = true;
    }
    onActiveFocusChanged: if (!activeFocus) keyboard = false
    function reveal() { if (current >= 0 && current < view.count) view.positionViewAtIndex(current, ListView.Center); }
    onCurrentChanged: Qt.callLater(rf.reveal)
    onHeightChanged: Qt.callLater(rf.reveal)

    FocusRing { shown: rf.activeFocus && !rf.lit; radius: Theme.r1 }

    ListView {
        id: view
        anchors.fill: parent
        clip: true
        spacing: 2
        boundsBehavior: Flickable.StopAtBounds
        model: rf.files
        onCountChanged: Qt.callLater(rf.reveal)
        FluidHighlight { parent: view.contentItem; target: rf.lit; ring: rf.keyboard && rf.activeFocus; fill: Theme.wash(2); radius: Theme.r1 }
        delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property bool chosen: index === rf.current
            onChosenChanged: if (chosen) rf.lit = row
            Component.onCompleted: if (chosen) rf.lit = row
            Component.onDestruction: if (rf.lit === row) rf.lit = null
            width: view.width
            height: Math.max(Theme.sp(40), rowWords.implicitHeight + Theme.s2)
            Accessible.role: Accessible.ListItem
            Accessible.name: row.modelData.path + ", " + row.modelData.add + " added, " + row.modelData.del + " removed"
            Accessible.selected: row.chosen
            Accessible.onPressAction: rf.picked(row.index)
            Rectangle {
                anchors.fill: parent
                radius: Theme.r1
                color: rowArea.containsMouse && !row.chosen ? Theme.rowHover : "transparent"
            }
            Column {
                id: rowWords
                x: Theme.s2
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - Theme.s2 * 2
                spacing: 1
                Label {
                    id: pathLabel
                    width: parent.width
                    elide: Text.ElideMiddle
                    text: row.modelData.path
                    size: Theme.tSub
                    font.family: Theme.fontMono || Theme.fontText
                    color: row.chosen ? Theme.textPrimary : Theme.textSecondary
                }
                Row {
                    spacing: Theme.s2
                    Label { text: "+" + row.modelData.add; size: Theme.tFootnote; color: Theme.green; tabular: true }
                    Label { text: "−" + row.modelData.del; size: Theme.tFootnote; color: Theme.redText; tabular: true }
                }
            }
            MouseArea {
                id: rowArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { rf.keyboard = false; rf.picked(row.index); }
            }
            Tip { text: row.modelData.path; shown: rowArea.containsMouse && pathLabel.truncated; below: true }
        }
    }
    ScrollFade { flickable: view }
    ScrollHint { flickable: view; inside: true }
}
