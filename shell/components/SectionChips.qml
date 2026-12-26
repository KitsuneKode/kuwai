import QtQuick
import qs.config

Row {
    id: chips

    property var model: []
    property string current: ""
    signal picked(string id)

    spacing: 2
    activeFocusOnTab: true
    Accessible.role: Accessible.PageTabList
    Accessible.name: ((chips.model || []).find(o => o.id === chips.current) || {}).label || ""
    readonly property int currentIndex: (chips.model || []).findIndex(o => o.id === chips.current)
    property ListKeys keys: ListKeys {
        axis: "horizontal"
        activate: false
        count: (chips.model || []).length
        current: chips.currentIndex
        onMoved: i => chips.picked(chips.model[i].id)
    }
    Keys.onPressed: e => { if (chips.keys.handle(e)) e.accepted = true; }

    Repeater {
        model: chips.model
        delegate: Rectangle {
            id: sec
            required property var modelData
            required property int index
            readonly property bool on: chips.current === modelData.id
            readonly property int badge: modelData.badge || 0
            readonly property string said: badge > 0 ? ", " + badge + " " + (modelData.badgeWord || "unread") : ""
            width: Theme.sp(24) + 6; height: Theme.sp(24); radius: Theme.r2
            color: on ? Theme.wash(3) : secArea.containsMouse ? Theme.wash(1) : "transparent"
            border.width: 1
            border.color: on ? Theme.chosenEdge : "transparent"
            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
            Accessible.role: Accessible.PageTab
            Accessible.name: modelData.label + said
            Accessible.selected: on
            Accessible.onPressAction: chips.picked(sec.modelData.id)
            Icon {
                anchors.centerIn: parent
                nerd: sec.modelData.glyph
                size: Theme.sp(13)
                color: sec.on ? Theme.textPrimary : secArea.containsMouse ? Theme.textSecondary : Theme.textTertiary
            }
            Rectangle {
                visible: sec.badge > 0 && !sec.on
                anchors { right: parent.right; top: parent.top; rightMargin: Theme.sp(5); topMargin: Theme.sp(4) }
                width: Theme.sp(6); height: width; radius: width / 2
                color: sec.modelData.tone || Theme.blue
            }
            MouseArea { id: secArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: chips.picked(sec.modelData.id) }
            FocusRing { focusOf: chips; visible: shown && sec.on; cornerRadius: sec.radius }
            Tip { text: sec.modelData.label + sec.said + "  Alt+" + (sec.index + 1); shown: secArea.containsMouse; below: true }
        }
    }
}
