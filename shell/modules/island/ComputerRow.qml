import QtQuick
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services

Item {
    id: row
    property var computer: ({})
    readonly property string name: computer.name || ""
    readonly property bool away: !!computer.hidden
    readonly property var face: Computers.faceOf(computer)
    readonly property color tone: face.tone === "good" ? Theme.green : face.tone === "warn" ? Theme.orange : Theme.textTertiary
    readonly property bool reach: over.hovered || toggle.activeFocus
    width: parent ? parent.width : 0
    implicitHeight: line.implicitHeight
    height: implicitHeight
    HoverHandler { id: over }

    Rectangle {
        anchors { fill: parent; margins: Theme.s1 }
        radius: Theme.r2
        color: over.hovered && !row.away ? Theme.wash(2) : "transparent"
    }
    Pressable {
        id: press
        anchors { fill: parent; margins: Theme.s1 }
        row: true
        enabled: !row.away
        label: (row.face.action === "Show" ? "Show " : "Open ") + row.name + (row.face.state ? ", " + row.face.state : "") + (row.face.sub ? ", " + row.face.sub : "")
        onActivated: Computers.open(row.name)
    }
    ListRow {
        id: line
        width: parent.width - (Theme.textScale >= 1.5 ? toggle.width + Theme.s2 : 0)
        title: row.name
        titleColor: row.away || row.face.tone === "off" ? Theme.textSecondary : Theme.textPrimary
        sub: row.away ? "" : row.face.sub
        stateText: row.away ? "" : row.face.state
        stateColor: row.tone
        stateOpacity: row.reach && !stacked ? 0 : 1
        lead: Icon {
            anchors.centerIn: parent
            name: row.face.state === "Reconnecting" ? "wifi-slash" : "desktop-tower"
            size: Theme.sp(Theme.glyphM)
            color: row.away ? Theme.textTertiary : row.face.tone === "warn" ? Theme.orange : row.face.tone === "off" ? Theme.textTertiary : Theme.textSecondary
        }
    }
    Ui.Button {
        id: toggle
        anchors { right: parent.right; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
        kind: "quiet"
        icon: row.away ? "eye" : "eye-slash"
        label: (row.away ? "Show " : "Hide ") + row.name + (row.away ? " again" : "")
        opacity: row.away || row.reach ? 1 : 0
        onClicked: Computers.hide(row.name, !row.away)
    }
}
