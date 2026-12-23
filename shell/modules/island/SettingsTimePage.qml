import QtQuick
import qs.config
import qs.components
import qs.components.ui
import qs.services

Column {
    spacing: 18
    SettingsGroup {
        title: "Clock"
        SettingsRow {
            key: "clock24"
            label: "24-hour time"
            Toggle { on: Settings.clock24; onToggled: Settings.set("clock24", !Settings.clock24) }
        }
        SettingsRow {
            key: "showSeconds"
            label: "Show seconds"; detail: "Wakes the clock every second"
            Toggle { on: Settings.showSeconds; onToggled: Settings.set("showSeconds", !Settings.showSeconds) }
        }
    }
    SettingsGroup {
        title: "Reminders"
        SettingsRow {
            visible: Reminders.items.length === 0
            label: "No reminders yet"; detail: "Type “remind me in 20m tea” in the launcher"
        }
        Repeater {
            model: Reminders.items
            SettingsRow {
                id: remRow
                required property var modelData
                label: modelData.text; detail: Reminders.when(modelData.at)
                Button { height: Theme.sp(30); size: Theme.tSub; text: "Remove"; label: "Remove " + remRow.modelData.text; onClicked: Reminders.cancel(remRow.modelData.id) }
            }
        }
    }
    SettingsGroup {
        title: "Alarms"
        SettingsRow {
            visible: Alarms.items.length === 0
            label: "No alarms yet"; detail: "Set one in the calendar’s Alarms tab, or type “alarm 7:30” in the launcher"
        }
        Repeater {
            model: Alarms.items
            SettingsRow {
                id: alRow
                required property var modelData
                label: modelData.label; detail: modelData.on === false ? Alarms.timeOf(modelData) + " · Off" : Dates.weekdayTime(modelData.at)
                Button { height: Theme.sp(30); size: Theme.tSub; text: "Remove"; label: "Remove " + alRow.modelData.label; onClicked: Alarms.cancel(alRow.modelData.id) }
            }
        }
        SettingsRow {
            label: "Wake from sleep"
            detail: Alarms.canWake ? "Wakes a minute before an alarm" : "Alarms ring when it next wakes"
        }
    }
    SettingsGroup {
        title: "Notes and focus"
        SettingsRow { label: "Quick note"; detail: KeyBinds.chordFor("SUPER+CTRL+J") + ", or \"note …\" in the launcher"
            Button { height: Theme.sp(30); size: Theme.tSub; text: "Open"; onClicked: Notes.open() } }
        SettingsRow { label: "Pomodoro"; detail: "\"pomodoro\" in the launcher" }
    }
    SettingsGroup {
        title: "Breaks and bedtime"
        SettingsRow {
            key: "breakReminders"
            label: "Break reminders"; detail: "Once per stretch. Five minutes away resets it."
            Toggle { on: Settings.breakReminders; label: "Break reminders"; onToggled: Settings.set("breakReminders", !Settings.breakReminders) }
        }
        SettingsRow {
            key: "breakMins"
            visible: Settings.breakReminders
            label: "Remind me after"
            Segmented {
                options: [{ id: "40", label: "40 min" }, { id: "50", label: "50 min" }, { id: "60", label: "1 h" }, { id: "90", label: "90 min" }]
                current: String(Settings.breakMins)
                onPicked: id => Settings.set("breakMins", Number(id))
            }
        }
        SettingsRow {
            key: "sleepReminder"
            label: "Bedtime nudge"; detail: "A wind-down nudge past this hour"
            Toggle { on: Settings.sleepReminder; label: "Bedtime nudge"; onToggled: Settings.set("sleepReminder", !Settings.sleepReminder) }
        }
        SettingsRow {
            key: "sleepAt"
            visible: Settings.sleepReminder
            label: "Remind me past"
            Segmented {
                options: [{ id: "23:30", label: "23:30" }, { id: "00:00", label: "00:00" }, { id: "00:30", label: "00:30" }, { id: "01:00", label: "01:00" }]
                current: Settings.sleepAt
                onPicked: id => Settings.set("sleepAt", id)
            }
        }
    }
}
