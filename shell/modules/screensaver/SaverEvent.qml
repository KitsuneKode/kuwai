import QtQuick
import qs.config
import qs.components
import qs.services
import "../../services/notifPrivacy.mjs" as Privacy
import "saverEvent.mjs" as Logic

Row {
    id: line

    property bool active: true
    property real now: Date.now()
    property bool locked: false
    property int size: Theme.tLockLine
    property color color: "white"
    property real maxWidth: 0

    readonly property string choice: Settings.screensaverEvent
    readonly property var event: !active || choice === "off" ? null : Calendar.nextAfter(now, Logic.windowMs)
    readonly property string place: Logic.namePlace(choice, locked || Saver.locked)
    readonly property string named: event && place ? Privacy.eventTitle(event, Notifs.privacyFor(place)) : ""
    readonly property var words: event ? Logic.line(event, now, {
        at: Dates.time(event.start),
        dayOffset: Dates.dayOffset(new Date(event.start), new Date(now)),
        tomorrow: Dates.words.tomorrow,
        named: named
    }) : null

    spacing: Math.max(Theme.s1, Math.round(size * Theme.lockChipGap))

    Icon {
        id: mark
        anchors.verticalCenter: parent.verticalCenter
        name: line.words && line.words.call ? "video-camera" : "calendar-blank"
        size: Math.round(line.size * Theme.textScale)
        color: line.color
    }
    Row {
        id: lineText
        anchors.verticalCenter: parent.verticalCenter
        Label {
            id: title
            anchors.verticalCenter: parent.verticalCenter
            text: line.words ? line.words.name : ""
            size: line.size; weight: Theme.wMedium
            color: line.color
            elide: Text.ElideRight
            width: line.maxWidth > 0 ? Math.min(implicitWidth, Math.max(0, line.maxWidth - mark.width - line.spacing - when.implicitWidth)) : implicitWidth
        }
        Label {
            id: when
            anchors.verticalCenter: parent.verticalCenter
            text: line.words ? line.words.when : ""
            size: line.size; weight: Theme.wMedium; tabular: true
            color: line.color
        }
    }

    Accessible.role: Accessible.StaticText
    Accessible.name: line.words ? line.words.name + line.words.when + (line.words.call ? ", with a call link" : "") : ""
}
