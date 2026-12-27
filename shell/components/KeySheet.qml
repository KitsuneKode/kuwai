// Every key a surface knows, on one sheet (?, F1 or ⌃/ toggles it).
// Grouped in columns, keys drawn as keycaps, the sheet fading in over a
// backdrop with a 2% rise (140ms ease-out; 90ms out). Any key or click closes.
//
//   KeySheet {
//       sections: [{ title: "Paste", items: [{ k: ["↵"], t: "Paste into the window you came from" }, …] }, …]
//       columns: 3
//   }
import QtQuick
import qs.config

Item {
    id: sheet

    property var sections: []
    property int columns: 3
    property string title: "Keyboard shortcuts"
    property bool open: false
    property real inset: 28
    property real keysW: 92
    property real corner: 24

    anchors.fill: parent
    z: 40
    visible: opacity > 0.01
    Accessible.role: Accessible.Dialog
    Accessible.name: sheet.title
    opacity: open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: sheet.open ? Theme.microMs : Theme.durExit; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

    // Keys from whoever owns the keyboard: anything closes it.
    function key(event) {
        if (!open) return false;
        const down = event.key === Qt.Key_Down || event.key === Qt.Key_PageDown, up = event.key === Qt.Key_Up || event.key === Qt.Key_PageUp;
        if (page.contentHeight > page.height + 1 && (down || up)) {
            page.contentY = Math.max(0, Math.min(page.contentHeight - page.height, page.contentY + (down ? 1 : -1) * Theme.sp(56)));
            return true;
        }
        open = false;
        return true;
    }

    Rectangle {
        anchors.fill: parent
        radius: sheet.corner
        color: Theme.sheet(Qt.rgba(0.05, 0.05, 0.07, 0.86))
        MouseArea { anchors.fill: parent; onClicked: sheet.open = false }
        Accessible.role: Accessible.Button
        Accessible.name: "Close " + sheet.title.toLowerCase()
        Accessible.onPressAction: sheet.open = false
    }

    Item {
        id: body
        anchors.fill: parent
        anchors.margins: sheet.inset
        transform: Translate { y: sheet.open || Theme.reduceMotion ? 0 : 8 }

        Label {
            id: head
            text: sheet.title
            size: Theme.tTitle3
            weight: Theme.wSemibold
        }
        Label {
            anchors { right: parent.right; verticalCenter: head.verticalCenter }
            visible: head.width + width + Theme.s2 <= parent.width
            text: "any key to close"
            size: Theme.tFootnote
            color: Theme.textTertiary
        }

        Flickable {
            id: page
            anchors { left: parent.left; right: parent.right; top: head.bottom; topMargin: Math.min(18, sheet.inset); bottom: parent.bottom }
            clip: true
            contentHeight: cols.implicitHeight
            interactive: contentHeight > height + 1
            boundsBehavior: Flickable.StopAtBounds
        Row {
            id: cols
            width: parent.width
            spacing: sheet.inset
            readonly property real colW: (body.width - spacing * (sheet.columns - 1)) / sheet.columns
            Repeater {
                model: sheet.columns
                Column {
                    id: col
                    required property int index
                    width: parent.colW
                    spacing: 18
                    Repeater {
                        model: sheet.sections.filter((s, i) => i % sheet.columns === col.index)
                        Column {
                            id: sec
                            required property var modelData
                            width: col.width
                            spacing: 7
                            Label {
                                text: sec.modelData.title.toUpperCase()
                                size: Theme.tFootnote
                                weight: Theme.wSemibold
                                extraTracking: 0.8
                                color: Theme.textTertiary
                            }
                            Repeater {
                                model: sec.modelData.items
                                Item {
                                    id: line
                                    required property var modelData
                                    width: sec.width
                                    height: Theme.sp(22)
                                    Row {
                                        id: caps
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 3
                                        Repeater { model: line.modelData.k; KeyCap { required property string modelData; text: modelData; height: Theme.sp(size + Theme.s2) } }
                                    }
                                    Label {
                                        anchors { left: parent.left; leftMargin: Math.max(Theme.sp(sheet.keysW), caps.width + Theme.s2); right: parent.right; verticalCenter: parent.verticalCenter }
                                        elide: Text.ElideRight
                                        text: line.modelData.t
                                        size: Theme.tSub
                                        color: Theme.textSecondary
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        }
        ScrollFade { flickable: page }
        ScrollHint { flickable: page; inside: true }
    }
}
