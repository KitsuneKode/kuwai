import QtQuick
import qs.config
import qs.components
import qs.services
import "../../services/notifPrivacy.mjs" as Privacy
import "lockSamples.mjs" as Samples

Column {
    id: agenda
    property real now: Date.now()
    property bool sample: false
    property real plate: 0
    property int most: 4
    property color ink: "white"
    readonly property bool bare: rows.length === 0
    readonly property var today: {
        const midnight = new Date(now);
        midnight.setHours(24, 0, 0, 0);
        return (sample ? Samples.events(now) : Calendar.events).filter(e => e.end > now && e.start < midnight.getTime() || sample);
    }
    readonly property var rows: today.slice(0, most)
    function titleOf(e) { return (sample ? e.title : Privacy.eventTitle(e, Notifs.privacyFor("lock"))) || "Event"; }
    function whenOf(e) { return e.allDay ? "All day" : e.start <= now ? "Now" : Dates.time(e.start); }
    width: Theme.sp(430)
    spacing: Theme.s2

    Item {
        width: parent.width
        height: list.implicitHeight + (agenda.bare ? 0 : 2 * Theme.s4)
        GlassCard {
            visible: !agenda.bare
            anchors.fill: parent
            radius: Theme.r4
            tint: Theme.plated(agenda.plate, Theme.platter.a)
            sheen: 0
            darkRing: 0
            edgeColor: Theme.edge(3)
        }
        Column {
            id: list
            anchors { left: parent.left; right: parent.right; margins: agenda.bare ? 0 : Theme.s4; verticalCenter: parent.verticalCenter }
            spacing: Theme.s3
            Label {
                visible: agenda.bare
                width: parent.width
                text: "Nothing else today"
                size: Theme.tLockBody; weight: Theme.wMedium
                color: agenda.ink
            }
            Repeater {
                model: agenda.rows
                Row {
                    id: line
                    required property var modelData
                    width: list.width
                    spacing: Theme.s3
                    Label {
                        id: when
                        width: Theme.sp(72)
                        text: agenda.whenOf(line.modelData)
                        size: Theme.tCallout; weight: Theme.wMedium; tabular: true
                        color: Qt.rgba(1, 1, 1, 0.8)
                    }
                    Label {
                        width: line.width - when.width - line.spacing
                        elide: Text.ElideRight
                        text: agenda.titleOf(line.modelData)
                        size: Theme.tCallout; weight: Theme.wSemibold
                        color: "white"
                    }
                    Accessible.role: Accessible.StaticText
                    Accessible.name: when.text + ", " + agenda.titleOf(modelData)
                }
            }
            Label {
                visible: agenda.today.length > agenda.rows.length
                text: agenda.today.length - agenda.rows.length + " more today"
                size: Theme.tBody
                color: Qt.rgba(1, 1, 1, 0.72)
            }
        }
    }
}
