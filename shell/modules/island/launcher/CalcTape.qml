import QtQuick
import qs.config
import qs.components

Item {
    id: tapeView
    property var tape: []
    property int selected: -1
    signal copied(var entry)
    signal stepped(int by)
    Keys.onUpPressed: stepped(1)
    Keys.onDownPressed: stepped(-1)

    Label {
        id: head
        x: Theme.s3
        text: "Tape"
        size: Theme.tFootnote
        weight: Theme.wSemibold
        color: Theme.textTertiary
        extraTracking: 0.4
    }
    ListView {
        id: rows
        anchors { left: parent.left; right: parent.right; top: head.bottom; topMargin: Theme.s1; bottom: parent.bottom }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: tapeView.tape
        Accessible.role: Accessible.List
        Accessible.name: "Tape"
        delegate: Item {
            id: entry
            required property var modelData
            required property int index
            readonly property bool chosen: index === tapeView.selected
            width: rows.width
            height: Theme.sp(30)
            Rectangle {
                anchors.fill: parent
                radius: Theme.r1
                color: entry.chosen ? Theme.tint(Theme.accent, 0.18) : Theme.rowHover
                opacity: entry.chosen || area.containsMouse ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.hoverMs } }
            }
            Label {
                anchors { left: parent.left; leftMargin: Theme.s3; right: value.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                elide: Text.ElideRight
                text: entry.modelData.expr + " ="
                size: Theme.tSub
                color: Theme.textTertiary
                tabular: true
            }
            Label {
                id: value
                anchors { right: parent.right; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                width: Math.min(implicitWidth, entry.width * 0.6)
                elide: Text.ElideLeft
                horizontalAlignment: Text.AlignRight
                text: entry.modelData.value
                size: Theme.tCallout
                weight: Theme.wMedium
                color: Theme.textPrimary
                rounded: true
                tabular: true
            }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: tapeView.copied(entry.modelData)
            }
            Accessible.role: Accessible.ListItem
            Accessible.name: entry.modelData.expr + " = " + entry.modelData.value
            Accessible.description: "Click to copy"
            Accessible.selected: entry.chosen
            Accessible.onPressAction: tapeView.copied(entry.modelData)
        }
    }
    ScrollFade { flickable: rows }
    ScrollHint { flickable: rows; inside: true }
}
