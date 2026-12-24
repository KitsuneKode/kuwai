import QtQuick
import qs.config
import qs.components
import qs.services
import "../../services/notifPrivacy.mjs" as Privacy

Rectangle {
    id: today
    property real now: Date.now()
    TickListener { every: "minute"; running: today.visible; triggeredOnStart: true; onTriggered: today.now = Date.now() }
    readonly property var next: {
        const end = new Date(now); end.setHours(23, 59, 59, 999);
        const later = end.getTime() + 86400000;
        return (Calendar.events || []).find(e => !e.allDay && e.end > now && e.start < later) || null;
    }
    readonly property string named: next ? (Privacy.eventTitle(next, Notifs.privacyFor("desktop")) || "Busy") : ""
    function open() { Notifs.setCenter(false, "key"); Island.open("calendar", Notifs.centerScreen, "key"); }
    activeFocusOnTab: true
    FocusRing { cornerRadius: Theme.r3 }
    height: Math.max(Theme.sp(64), textCol.implicitHeight + Theme.s4)
    radius: Theme.r3
    color: todayArea.containsMouse ? Theme.tileHover : Theme.card
    border.width: 1
    border.color: todayArea.containsMouse ? Theme.edge(2) : Theme.cardEdge
    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
    Behavior on border.color { ColorAnimation { duration: Theme.hoverMs } }

    Row {
        anchors { fill: parent; leftMargin: Theme.s3; rightMargin: Theme.s3 }
        spacing: Theme.s3
        Column {
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.sp(52)
            Label { text: Dates.shortDate(today.now).split(/[, ]+/)[0]; size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.redText }
            Label { text: String(new Date(today.now).getDate()); size: Theme.tTitle2; weight: Theme.wSemibold; color: Theme.textPrimary; tabular: true }
        }
        Rectangle { width: 1; height: parent.height - Theme.s4; anchors.verticalCenter: parent.verticalCenter; color: Theme.wash(1) }
        Column {
            id: textCol
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - Theme.sp(52) - weather.width - 1 - Theme.s3 * 3
            spacing: 2
            Label {
                width: parent.width
                text: today.next ? today.named : "Nothing else today"
                size: Theme.tBody; weight: Theme.wMedium
                color: today.next ? Theme.textPrimary : Theme.textSecondary
                wrapMode: Text.Wrap; maximumLineCount: 2
                elide: Text.ElideRight
            }
            Label {
                visible: !!today.next
                width: parent.width
                text: !today.next ? "" : today.next.start <= today.now ? "Now · until " + Dates.time(today.next.end)
                                    : Dates.day(today.next.start, today.now) + " · " + Dates.time(today.next.start)
                size: Theme.tFootnote; color: Theme.textTertiary
                wrapMode: Text.Wrap; maximumLineCount: 2
                elide: Text.ElideRight
            }
        }
        Column {
            id: weather
            visible: Weather.ok
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Row {
                anchors.right: parent.right
                spacing: Theme.s1
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.textSecondary
                    nerd: Weather.glyph
                    size: Theme.tTitle3
                }
                Label { anchors.verticalCenter: parent.verticalCenter; text: Weather.temp + "°"; size: Theme.tHeadline; weight: Theme.wSemibold; tabular: true; color: Weather.stale ? Theme.textSecondary : Theme.textPrimary }
            }
            Label { visible: Weather.stale; anchors.right: parent.right; text: "at " + Dates.time(Weather.fetchedAt); size: Theme.tFootnote; color: Theme.textTertiary }
        }
    }
    MouseArea {
        id: todayArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        Accessible.ignored: true
        onClicked: { Notifs.setCenter(false, "pointer"); Island.open("calendar", Notifs.centerScreen, "pointer"); }
    }
    Accessible.role: Accessible.Button
    Accessible.onPressAction: today.open()
    Accessible.name: "Today, " + Dates.longDate(today.now) + (today.next ? ". Next: " + today.named : "") + (Weather.ok ? ". " + Weather.temp + " degrees" + (Weather.aged ? ", " + Weather.aged : "") : "") + ". Open the calendar"
}
