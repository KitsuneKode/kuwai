import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services

Column {
    id: powerCol
    spacing: 18
    readonly property var ruleHints: Idle.ruleHints()
    SettingsGroup {
        title: "Right now"
        SettingsRow {
            label: Idle.nextText
            detail: Idle.summary
            Icon { name: Caffeine.holdsUnlocked ? Caffeine.icon : Idle.held ? "coffee" : "moon-stars"; color: Caffeine.holdsUnlocked ? Theme.yellow : Theme.textSecondary }
        }
        Repeater {
            model: Idle.holdLines
            SettingsRow {
                required property var modelData
                label: modelData.text
                Chip {
                    text: modelData.kind === "caffeine" ? Caffeine.purpose : Idle.steps.lockAnyway > 0 ? "Until lock anyway" : "Idle paused"
                    tone: Idle.steps.lockAnyway > 0 ? Theme.textSecondary : Theme.orange
                }
            }
        }
    }
    SettingsGroup {
        title: "Idle"
        SettingsRow {
            key: "idleOwner"
            label: "Who handles idle"; detail: Idle.ownerError || (Idle.confirmedOwner === "shell" ? "Dims, locks and sleeps at the times below" : "Your own setup does it. The times below are off.")
            Segmented {
                options: [{ id: "shell", label: "kuwai" }, { id: "hypridle", label: "My own setup" }]
                current: Settings.idleOwner
                onPicked: id => Settings.set("idleOwner", id)
            }
        }
        SettingsRow {
            key: "idlePowerOff"
            label: "Turn screens off on idle"
            enabled: Idle.enabled
            detail: !Settings.idlePowerOff ? "Timers paused. Your times are saved."
                : !Battery.present ? (Settings.idleOffAc ? "Uses the screen off time on power" : "Screen off is set to Never")
                : !Settings.idleOffAc && !Settings.idleOffBattery ? "Choose a time first. Both are set to Never."
                : "Use the separate times for power and battery"
            Toggle {
                on: Settings.idlePowerOff
                label: "Turn screens off on idle"
                onToggled: Settings.set("idlePowerOff", !Settings.idlePowerOff)
            }
        }
    }
    SettingsGroup {
        title: "On power"
        enabled: Idle.enabled
        opacity: enabled ? 1 : 0.45
        SettingsRow { key: "idleDimAc"; label: "Dim the screen"; SecondsChoice { key: "idleDimAc"; values: [120, 180, 300, 0] } }
        SettingsRow { key: "idleLockAc"; label: "Lock"; SecondsChoice { key: "idleLockAc"; values: [180, 300, 900, 0] } }
        SettingsRow { key: "idleOffAc"; label: "Screen off"; detail: !Settings.idlePowerOff ? "Timer paused" : Settings.idleLockAc ? "After locking" : "After last input"; SecondsChoice { key: "idleOffAc"; values: [300, 600, 1200, 1800, 0] } }
        SettingsRow { key: "idleSleepAc"; label: "Sleep"; SecondsChoice { key: "idleSleepAc"; values: [1800, 3600, 0] } }
    }
    SettingsGroup {
        visible: Battery.present
        title: "On battery"
        enabled: Idle.enabled
        opacity: enabled ? 1 : 0.45
        SettingsRow { key: "idleDimBattery"; label: "Dim the screen"; SecondsChoice { key: "idleDimBattery"; values: [30, 60, 120, 0] } }
        SettingsRow { key: "idleLockBattery"; label: "Lock"; SecondsChoice { key: "idleLockBattery"; values: [120, 180, 600, 0] } }
        SettingsRow { key: "idleOffBattery"; label: "Screen off"; detail: !Settings.idlePowerOff ? "Timer paused" : Settings.idleLockBattery ? "After locking" : "After last input"; SecondsChoice { key: "idleOffBattery"; values: [60, 120, 300, 600, 0] } }
        SettingsRow { key: "idleSleepBattery"; label: "Sleep"; SecondsChoice { key: "idleSleepBattery"; values: [600, 900, 1800, 0] } }
    }
    PowerModeGroups { width: parent.width }
    SettingsGroup {
        title: "Staying awake"
        SettingsRow {
            visible: SettingsIndex.hasLid
            label: "Lid closed with a monitor"
            detail: SessionState.values["feature.clamshell"] !== "off"
                ? "Laptop screen turns off; keep working on your monitor"
                : "Locks and puts the laptop to sleep"
            Segmented {
                options: [{ id: "on", label: "Keep awake" }, { id: "off", label: "Sleep" }]
                current: SessionState.values["feature.clamshell"] !== "off" ? "on" : "off"
                onPicked: id => Quickshell.execDetached([Paths.bin + "/kuwai", "feature", "clamshell", id])
            }
        }
        SettingsRow {
            key: "idleNoSleepWhilePlaying"
            label: "Don't sleep while music plays"
            Toggle { on: Settings.idleNoSleepWhilePlaying; onToggled: Settings.set("idleNoSleepWhilePlaying", !Settings.idleNoSleepWhilePlaying) }
        }
        SettingsRow {
            key: "idleScreensWhileWork"
            label: "Keep screens on while work runs"
            detail: "While agents or updates run, on power"
            Toggle { on: Settings.idleScreensWhileWork; onToggled: Settings.set("idleScreensWhileWork", !Settings.idleScreensWhileWork) }
        }
        SettingsRow {
            key: "idleJobHold"
            label: "Pause automatic lock"
            detail: Settings.idleJobHold === "awake" ? "Locks as usual. On power, agents and other work keep running behind the lock"
                : Settings.idleJobHold === "manual" ? "Only when requested"
                : (Settings.idleJobHold === "work" ? "Tests and releases, plus agents and updates on power" : "Tests and releases") + " · Up to 2 hours. Lock manually to end."
            Segmented {
                options: [{ id: "manual", label: "Manual" }, { id: "tests", label: "Tests" }, { id: "work", label: "All work" }, { id: "awake", label: "Lock, stay awake" }]
                current: Settings.idleJobHold
                onPicked: id => Settings.set("idleJobHold", id)
            }
        }
        SettingsRow {
            label: "Stay awake"
            detail: Caffeine.stayAwake ? "Automatic lock paused " + Caffeine.endsText : "Keep the screen on and unlocked; ends when you lock"
            Segmented {
                enabled: Idle.enabled
                options: [{ id: "off", label: "Off" }, { id: "hour", label: "1 hour" }, { id: "until", label: "Until off" }, { id: "charging", label: "While charging" }]
                current: !Caffeine.stayAwake ? "off" : Caffeine.until > 0 ? "hour" : Caffeine.until < 0 ? "charging" : "until"
                onPicked: id => Caffeine.stay(id)
            }
        }
        SettingsRow {
            label: "Presentation"
            detail: Caffeine.presenting ? "Automatic lock paused " + Caffeine.endsText : "Hold the screen, automatic lock and notifications for one hour"
            Button {
                height: Theme.sp(30); size: Theme.tSub
                enabled: Idle.enabled
                text: Caffeine.presenting ? "End presentation" : "Present for 1 hour"
                onClicked: Caffeine.presenting ? Caffeine.stop() : Caffeine.present("hour")
            }
        }
        SettingsRow {
            key: "idleAwakeLockMins"
            label: "When kept awake, lock after"
            detail: "Except during presentations, calls, sharing or video"
            Segmented {
                options: [{ id: "30", label: "30 min" }, { id: "60", label: "1 h" }, { id: "120", label: "2 h" }, { id: "240", label: "4 h" }]
                current: String(Settings.idleAwakeLockMins)
                onPicked: id => Settings.set("idleAwakeLockMins", Number(id))
            }
        }
    }
    SettingsGroup {
        title: "Caffeine"
        SettingsRow {
            key: "caffeineMode"
            label: "Caffeine turns on"
            detail: Settings.caffeineMode === "login" ? "At login"
                  : Settings.caffeineMode === "work" ? "No sleep on power while work runs"
                  : "Only while Caffeine is on"
            Segmented {
                options: [{ id: "manual", label: "Manual" }, { id: "login", label: "At login" }, { id: "work", label: "While work runs" }]
                current: Settings.caffeineMode
                onPicked: id => Settings.set("caffeineMode", id)
            }
        }
        SettingsRow {
            key: "caffeineEffect"
            label: "Caffeine keeps on"
            detail: "Your automatic lock still applies"
            Segmented {
                options: [{ id: "awake", label: "Computer" }, { id: "displays", label: "Computer and displays" }]
                current: Settings.caffeineEffect
                onPicked: id => Settings.set("caffeineEffect", id)
            }
        }
        SettingsRow {
            key: "caffeineFor"
            label: "Caffeine lasts"
            detail: Caffeine.needsPower ? "Plug in first or choose a different duration" : Caffeine.on ? Caffeine.purpose + ", " + Caffeine.endsText : "Applies when you turn Caffeine on"
            Segmented {
                options: [{ id: "hour", label: "1 hour" }, { id: "until", label: "Until off" }, { id: "charging", label: "While charging" }]
                current: Settings.caffeineFor
                onPicked: id => Settings.set("caffeineFor", id)
            }
        }
        SettingsRow {
            key: "caffeinePersist"
            label: "Keep across restarts"
            detail: Settings.caffeinePersist ? "Remembers Caffeine after a reboot or logout; never Stay awake" : "This session only"
            Toggle { on: Settings.caffeinePersist; onToggled: Settings.set("caffeinePersist", !Settings.caffeinePersist) }
        }
    }
    SettingsGroup {
        title: "Restart and shut down"
        SettingsRow {
            key: "closeAppsFirst"
            label: "Let me save first"
            detail: Settings.closeAppsFirst ? "Each app can ask before you log out, restart or shut down" : "Everything closes at once"
            Toggle { on: Settings.closeAppsFirst; label: "Let me save first"; onToggled: Settings.set("closeAppsFirst", !Settings.closeAppsFirst) }
        }
    }
    Repeater {
        model: [
            { key: "idleAllowApps", title: "Keep awake when active", hint: "allow", label: "Keep awake when active",
              detail: "While one is on a screen you can see, nothing dims, fades or locks until lock anyway" },
            { key: "idleDenyApps", title: "Ignore idle blocks", hint: "deny", label: "Ignore idle blocks from",
              detail: "Their requests and fullscreen windows never keep the screen awake" }
        ]
        SettingsGroup {
            id: ruleGroup
            required property var modelData
            readonly property string key: modelData.key
            readonly property var list: key === "idleAllowApps" ? Settings.idleAllowApps : Settings.idleDenyApps
            readonly property var hints: powerCol.ruleHints[modelData.hint] || []
            function add(text) {
                if (Idle.addRule(key, text)) entry.clear();
                else entry.bad = entry.text.trim() !== "";
            }
            title: modelData.title
            SettingsRow {
                key: ruleGroup.key
                label: ruleGroup.modelData.label
                detail: ruleGroup.modelData.detail
            }
            Item {
                width: parent.width
                height: body.height + Theme.s3
                Column {
                    id: body
                    x: Theme.rowInset + Theme.s1
                    width: parent.width - 2 * x
                    spacing: Theme.s2
                    Label {
                        visible: ruleGroup.list.length === 0
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: "No apps yet"
                        size: Theme.tFootnote
                        color: Theme.textTertiary
                    }
                    Flow {
                        visible: ruleGroup.list.length > 0
                        width: parent.width
                        spacing: Theme.s1
                        Repeater {
                            model: ruleGroup.list
                            Button {
                                required property var modelData
                                height: Theme.sp(Theme.rowMark); size: Theme.tSub
                                kind: "secondary"
                                icon: "x"
                                text: modelData
                                label: "Remove " + modelData
                                onClicked: Idle.removeRule(ruleGroup.key, modelData)
                            }
                        }
                    }
                    Label {
                        visible: ruleGroup.hints.length > 0
                        width: parent.width
                        text: ruleGroup.key === "idleAllowApps" ? "Open now" : "Asking, fullscreen or open now"
                        size: Theme.tFootnote
                        color: Theme.textTertiary
                    }
                    Flow {
                        visible: ruleGroup.hints.length > 0
                        width: parent.width
                        spacing: Theme.s1
                        Repeater {
                            model: ruleGroup.hints
                            Button {
                                required property var modelData
                                height: Theme.sp(Theme.rowMark); size: Theme.tSub
                                kind: "quiet"
                                icon: "plus"
                                text: modelData
                                label: "Add " + modelData
                                onClicked: ruleGroup.add(modelData)
                            }
                        }
                    }
                    Row {
                        width: parent.width
                        spacing: Theme.s2
                        Field {
                            id: entry
                            width: parent.width - addButton.width - parent.spacing
                            placeholder: "App or window class"
                            name: "Add to " + ruleGroup.modelData.label
                            maximumLength: Idle.ruleLength
                            onEdited: bad = false
                            onAccepted: ruleGroup.add(text)
                        }
                        Button {
                            id: addButton
                            text: "Add"
                            enabled: entry.text.trim() !== ""
                            onClicked: ruleGroup.add(entry.text)
                        }
                    }
                }
            }
        }
    }
    SettingsStartupGroup {}
}
