import QtQuick
import qs.config
import qs.components
import qs.services
import "../../services/notifPrivacy.mjs" as Privacy
import "lockSamples.mjs" as Samples

Item {
    id: line
    property real now: Date.now()
    property real plate: 0
    property real within: 4 * 3600000
    property bool allowed: true
    property bool sample: false
    readonly property var event: !allowed ? null : sample ? Samples.events(now)[0] : Calendar.nextToday(now, within)
    readonly property string title: !event ? "" : sample ? event.title : Privacy.eventTitle(event, Notifs.privacyFor("lock"))
    readonly property string at: event ? "at " + Dates.time(event.start) : ""
    visible: event !== null
    width: Math.min(Theme.sp(430), row.implicitWidth + Theme.s5)
    height: row.implicitHeight + Theme.s3

    GlassCard {
        anchors.fill: parent
        radius: height / 2
        tint: Theme.plated(line.plate, Theme.platter.a)
        sheen: 0
        darkRing: 0
        edgeColor: Theme.edge(3)
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.sp(Theme.s1)
        Icon {
            id: mark
            anchors.verticalCenter: parent.verticalCenter
            name: "clock"
            size: Theme.sp(Theme.glyphS)
            color: Qt.rgba(1, 1, 1, 0.72)
        }
        Label {
            id: titleLabel
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Theme.sp(430) - Theme.s5 - mark.width - when.implicitWidth - 2 * row.spacing)
            elide: Text.ElideRight
            text: line.title || "Event"
            size: Theme.tCallout; weight: Theme.wSemibold
            color: "white"
        }
        Label {
            id: when
            anchors.verticalCenter: parent.verticalCenter
            text: line.at
            size: Theme.tCallout; weight: Theme.wMedium; tabular: true
            color: Qt.rgba(1, 1, 1, 0.72)
        }
    }
    Accessible.role: Accessible.StaticText
    Accessible.name: (line.title || "Event") + " " + line.at
}
