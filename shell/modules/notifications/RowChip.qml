// A small pill button on a notification row (its actions, Reply, snooze times).
import QtQuick
import qs.config
import qs.components

Rectangle {
    id: chip
    property string text
    property string glyph: ""
    property bool filled: false
    signal clicked()
    height: Theme.sp(26); radius: height / 2
    width: chipRow.implicitWidth + 20
    color: chip.filled
        ? (chipArea.containsMouse ? Qt.lighter(Theme.accentFill, 1.1) : Theme.accentFill)
        : (chipArea.containsMouse ? Theme.pillHover : Theme.pill)
    border.width: 1
    border.color: chip.filled ? Qt.alpha(Theme.accent, 0.5) : chipArea.containsMouse ? Theme.edge(2) : Theme.edge(1)
    // The keyboard: Space or ↵ (reached from the row: Space, or S for snooze).
    activeFocusOnTab: visible
    Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { chip.clicked(); e.accepted = true; } }
    FocusRing { cornerRadius: height / 2 }
    Accessible.role: Accessible.Button
    Accessible.name: chip.text
    Accessible.onPressAction: chip.clicked()
    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
    Behavior on border.color { ColorAnimation { duration: Theme.hoverMs } }
    Row {
        id: chipRow
        anchors.centerIn: parent
        spacing: 5
        Icon { visible: chip.glyph !== ""; anchors.verticalCenter: parent.verticalCenter; nerd: chip.glyph; size: Theme.sp(Theme.tFootnote); color: chip.filled ? Theme.inkOnFill(Theme.accentFill) : Theme.textPrimary }
        Label { anchors.verticalCenter: parent.verticalCenter; text: chip.text; size: Theme.tSub; weight: Theme.wMedium; color: chip.filled ? Theme.inkOnFill(Theme.accentFill) : Theme.textPrimary }
    }
    MouseArea { id: chipArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: chip.clicked() }
}
