import QtQuick
import qs.config
import qs.components
import qs.services

Rectangle {
    id: button
    property string glyph: ""
    property string label: ""
    property bool small: false
    property color fill: small ? "transparent" : Theme.pill
    readonly property color ink: fill === Theme.pill || small ? Theme.textPrimary : Theme.contrastInk(fill)
    signal pressed()

    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    height: Theme.sp(small ? 26 : 40)
    width: glyph ? height : Math.min(word.implicitWidth, Theme.sp(96)) + Theme.s4
    radius: height / 2
    color: area.containsMouse ? (small ? Theme.pillHover : Qt.lighter(fill, 1.1)) : fill
    scale: area.pressed ? Theme.pressScale : 1
    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
    activeFocusOnTab: visible && Island.cardKeys
    FocusRing {}
    Accessible.role: Accessible.Button
    Accessible.name: button.label
    Accessible.onPressAction: button.pressed()
    Icon { visible: button.glyph !== ""; anchors.centerIn: parent; name: button.glyph; size: Theme.sp(button.small ? Theme.tFootnote : Theme.glyphM); color: button.small ? Theme.textSecondary : button.ink }
    Label { id: word; visible: button.glyph === ""; anchors.centerIn: parent; width: Math.min(implicitWidth, Theme.sp(96)); elide: Text.ElideRight; text: button.label; textFormat: Text.PlainText; size: Theme.tSub; weight: Theme.wMedium; color: button.ink }
    MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: button.pressed() }
    Tip { text: button.label; shown: area.containsMouse && button.glyph !== "" }
}
