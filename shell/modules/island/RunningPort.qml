import QtQuick
import qs.config
import qs.components
import "../../services/running.mjs" as R

Row {
    id: chip
    property var ports: []
    property bool spelled: false
    property real slot: 0
    readonly property var port: R.mainPort(ports)
    readonly property bool wide: !!port && port.reach !== "here"
    readonly property int others: ports.length - 1
    height: Theme.sp(22)
    spacing: Theme.s2
    Label {
        visible: chip.spelled
        anchors.verticalCenter: parent.verticalCenter
        text: chip.port ? R.reachText(chip.port) : ""
        size: Theme.tFootnote; weight: chip.wide ? Theme.wMedium : Theme.wRegular
        color: chip.wide ? Theme.orange : Theme.textTertiary
    }
    Rectangle {
        width: Math.max(chip.slot, inner.implicitWidth + Theme.s3); height: parent.height
        radius: Theme.r1
        color: chip.wide ? Theme.tint(Theme.orange, Theme.tintNotice) : Theme.pill
        Row {
            id: inner
            anchors.centerIn: parent
            spacing: Theme.s1
            Icon {
                visible: chip.wide
                anchors.verticalCenter: parent.verticalCenter
                name: "globe-simple"
                size: Theme.sp(Theme.tFootnote)
                color: Theme.orange
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: chip.port ? ":" + chip.port.port + (chip.others > 0 ? " +" + chip.others : "") : ""
                size: Theme.tFootnote; weight: Theme.wMedium; tabular: true
                color: chip.wide ? Theme.orange : Theme.textSecondary
            }
        }
        HoverHandler { id: over }
        Tip { text: chip.wide && !chip.spelled ? "Open to the network, not only this computer" : ""; shown: over.hovered && text !== ""; below: true }
    }
}
