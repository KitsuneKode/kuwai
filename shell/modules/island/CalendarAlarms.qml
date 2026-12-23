import QtQuick
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services

Column {
    id: page
    property bool shownNow: false
    property int hour: 7
    property int minute: 0
    readonly property var typed: Alarms.parse(field.text)
    spacing: Theme.s3

    function take(reason) { wheel.take(reason); }
    function addAlarm() {
        const t = typed;
        if (t) Alarms.addAt(t.hour, t.minute, t.label === "Alarm" ? "" : t.label);
        else Alarms.addAt(hour, minute, field.text.trim());
        field.clear();
    }
    onTypedChanged: if (typed) { hour = typed.hour; minute = typed.minute; wheel.show(typed.hour, typed.minute); }

    Rectangle {
        visible: Alarms.ringing !== null
        width: page.width
        height: Math.max(Theme.sp(56), ringText.implicitHeight + Theme.s3 * 2)
        radius: Theme.r3
        color: Theme.tint(Theme.orange, Theme.tintNotice)
        border.width: 1
        border.color: Theme.tint(Theme.orange, Theme.tintChip)
        Icon {
            id: ringIcon
            x: Theme.s3
            anchors.verticalCenter: parent.verticalCenter
            name: "alarm"
            style: "fill"
            size: Theme.sp(Theme.glyphM)
            color: Theme.orange
        }
        Label {
            id: ringText
            anchors { left: ringIcon.right; leftMargin: Theme.s3; right: ringBtns.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
            elide: Text.ElideRight
            text: Alarms.ringing ? Alarms.ringing.label + " · ringing" : ""
            size: Theme.tBody
            weight: Theme.wMedium
        }
        Row {
            id: ringBtns
            anchors { right: parent.right; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
            spacing: Theme.s2
            Ui.Button { kind: "quiet"; text: "Snooze"; onClicked: Alarms.snooze(Alarms.snoozeMinutes) }
            Ui.Button {
                id: ringStop
                primary: true; text: "Stop"; onClicked: Alarms.stop()
                readonly property bool ringingHere: Alarms.ringing !== null && page.shownNow
                onRingingHereChanged: if (ringingHere) Qt.callLater(() => ringStop.forceActiveFocus(Qt.TabFocusReason))
                Component.onCompleted: if (ringingHere) Qt.callLater(() => ringStop.forceActiveFocus(Qt.TabFocusReason))
            }
        }
    }

    TimeWheel {
        id: wheel
        rows: Theme.textScale >= 1.15 ? 3 : 5
        anchors.horizontalCenter: parent.horizontalCenter
        hour: page.hour
        minute: page.minute
        onEdited: (h, m) => { page.hour = h; page.minute = m; }
        onAccepted: page.addAlarm()
    }

    Column {
        width: page.width
        spacing: Theme.s1
        Row {
            spacing: Theme.s2
            Ui.Field {
                id: field
                width: page.width - alarmGo.width - Theme.s2
                placeholder: "Label, or type a time: 7:30 gym"
                name: "Alarm label or time"
                onAccepted: page.addAlarm()
                takesEscape: true
                onEscaped: { if (text !== "") clear(); else Island.back(); }
            }
            Ui.Button {
                id: alarmGo
                primary: true
                text: "Add"
                onClicked: page.addAlarm()
            }
        }
        Label {
            readonly property real at: page.typed ? page.typed.at : Alarms.nextAt(page.hour, page.minute)
            readonly property string name: page.typed ? (page.typed.label === "Alarm" ? "" : page.typed.label) : field.text.trim()
            width: page.width
            elide: Text.ElideRight
            text: "Rings " + (Dates.dayOffset(new Date(at)) === 0 ? "today" : "tomorrow") + " at " + Dates.time(at) + (name ? " · " + name : "")
            size: Theme.tFootnote
            color: Theme.textSecondary
        }
    }

    Item {
        visible: Alarms.items.length === 0
        width: page.width
        height: emptyCol.implicitHeight + Theme.s3 * 2
        Column {
            id: emptyCol
            anchors.centerIn: parent
            width: parent.width
            spacing: Theme.s1
            Icon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: "alarm"
                style: "duotone"
                size: Theme.sp(Theme.glyphXL)
                color: Theme.textTertiary
            }
            Label {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: "No alarms yet"
                size: Theme.tBody
                weight: Theme.wMedium
                color: Theme.textSecondary
            }
            Label {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: "Turn the wheel to a time and press Add."
                size: Theme.tFootnote
                color: Theme.textTertiary
            }
        }
    }

    Repeater {
        model: Alarms.items
        Item {
            id: alarmRow
            required property var modelData
            readonly property bool on: modelData.on !== false
            width: page.width
            height: Math.max(Theme.sp(52), rowText.implicitHeight + Theme.s2)
            Label {
                id: alarmTime
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                text: Alarms.timeOf(alarmRow.modelData)
                size: Theme.tTitle2
                weight: Theme.wMedium
                tabular: true
                rounded: true
                color: alarmRow.on ? Theme.textPrimary : Theme.textTertiary
            }
            Column {
                id: rowText
                anchors { left: alarmTime.right; leftMargin: Theme.s3; right: alarmCtl.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                Label {
                    width: parent.width
                    elide: Text.ElideRight
                    text: alarmRow.modelData.label
                    size: Theme.tBody
                    weight: Theme.wMedium
                    color: alarmRow.on ? Theme.textPrimary : Theme.textSecondary
                }
                Label {
                    width: parent.width
                    elide: Text.ElideRight
                    text: !alarmRow.on ? "Off" : alarmRow.modelData.snoozed ? "Snoozed until " + Dates.time(alarmRow.modelData.at) : Dates.day(new Date(alarmRow.modelData.at))
                    size: Theme.tFootnote
                    color: Theme.textTertiary
                }
            }
            Row {
                id: alarmCtl
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: Theme.s2
                Toggle {
                    anchors.verticalCenter: parent.verticalCenter
                    on: alarmRow.on
                    label: "The " + Alarms.timeOf(alarmRow.modelData) + " alarm"
                    onToggled: Alarms.setOn(alarmRow.modelData.id, !alarmRow.on)
                }
                Ui.Button {
                    anchors.verticalCenter: parent.verticalCenter
                    kind: "quiet"
                    icon: "trash"
                    label: "Delete the " + Alarms.timeOf(alarmRow.modelData) + " alarm"
                    onClicked: Alarms.cancel(alarmRow.modelData.id)
                }
            }
        }
    }

    Label {
        width: page.width
        wrapMode: Text.Wrap
        text: Alarms.canWake ? "Alarms wake the laptop from sleep" : "Alarms ring while the laptop is awake"
        size: Theme.tCaption
        color: Theme.textTertiary
    }
}
