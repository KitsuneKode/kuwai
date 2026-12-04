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
            width: 30; height: 24; radius: Theme.r2
            color: on ? Theme.wash(3) : secArea.containsMouse ? Theme.wash(1) : "transparent"
            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
            Accessible.role: Accessible.PageTab
            Accessible.name: modelData.label + (badge > 0 ? ", " + badge + " unread" : "")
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
                anchors { right: parent.right; top: parent.top; rightMargin: 5; topMargin: 4 }
                width: 6; height: 6; radius: 3
                color: Theme.blue
            }
            MouseArea { id: secArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: chips.picked(sec.modelData.id) }
            FocusRing { focusOf: chips; visible: shown && sec.on; cornerRadius: sec.radius }
            Tip { text: sec.modelData.label + (sec.badge > 0 ? ", " + sec.badge + " unread" : "") + "  Alt+" + (sec.index + 1); shown: secArea.containsMouse; below: true }
        }
    }
}
