import QtQuick
import qs.config
import qs.components

Rectangle {
    id: chip
    property string text
    property string icon: ""
    property bool removable: false
    property bool adds: false
    property bool option: false
    property bool quiet: false
    property bool origin: false
    property bool chosen: false
    property bool selected: false
    property real maxWidth: 0
    signal picked()
    signal removeRequested()

    readonly property string lead: adds ? "plus" : icon
    readonly property real natural: Theme.s3 * 2 + (lead !== "" ? mark.width + Theme.s1 : 0) + words.implicitWidth + (removable ? cross.width + Theme.s1 : 0)
    implicitHeight: Theme.sp(24)
    implicitWidth: maxWidth > 0 ? Math.min(natural, maxWidth) : natural
    width: implicitWidth
    height: implicitHeight
    radius: height / 2
    color: area.pressed || selected ? Theme.wash(4) : area.containsMouse || chosen ? Theme.wash(3) : adds || quiet ? "transparent" : Theme.wash(2)
    border.width: chosen ? Theme.focusRingW : 1
    border.color: chosen ? Theme.focusRing : selected || adds ? Theme.edge(2) : Theme.edge(1)
    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.checkable: selected
    Accessible.checked: selected
    scale: area.pressed ? Theme.pressScaleSmall : 1
    activeFocusOnTab: true
    Keys.onPressed: e => {
        if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { chip.picked(); e.accepted = true; }
        else if (chip.removable && (e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace)) { chip.removeRequested(); e.accepted = true; }
    }
    FocusRing { cornerRadius: chip.radius }
    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
    Behavior on scale { NumberAnimation { duration: area.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: chip.picked()
    }
    Row {
        anchors { left: parent.left; leftMargin: Theme.s3; verticalCenter: parent.verticalCenter }
        spacing: Theme.s1
        Icon {
            id: mark
            visible: chip.lead !== ""
            anchors.verticalCenter: parent.verticalCenter
            name: chip.lead
            size: Theme.sp(Theme.tCaption)
            color: chip.adds ? Theme.textTertiary : Theme.textSecondary
        }
        Label {
            id: words
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Math.max(0, chip.width - Theme.s3 * 2 - (mark.visible ? mark.width + Theme.s1 : 0) - (chip.removable ? cross.width + Theme.s1 : 0)))
            elide: Text.ElideRight
            text: chip.text
            size: Theme.tFootnote
            compact: true
            weight: Theme.wMedium
            color: chip.adds ? Theme.textTertiary : chip.option || chip.origin ? Theme.textSecondary : Theme.textPrimary
        }
        Item {
            id: cross
            visible: chip.removable
            Accessible.ignored: true
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.sp(Theme.tCaption)
            height: width
            Icon {
                anchors.centerIn: parent
                name: "x"
                size: Theme.sp(Theme.tCaption)
                color: crossArea.containsMouse ? Theme.textPrimary : Theme.textTertiary
            }
            MouseArea {
                id: crossArea
                anchors.fill: parent
                anchors.margins: -Theme.s2
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: chip.removeRequested()
            }
        }
    }
    Accessible.role: Accessible.Button
    Accessible.name: chip.adds ? "Add a " + chip.text.toLowerCase() + " filter" : chip.removable ? chip.text + ", remove with Delete" : chip.text
    Accessible.onPressAction: chip.removable ? chip.removeRequested() : chip.picked()
}
