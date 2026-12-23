import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services

Column {
    required property var settings
    spacing: 18
    SettingsGroup {
        SettingsRow {
            key: "screensaverWhen"
            label: "Show the screensaver"
            detail: Settings.screensaverWhen === "caffeine" ? "While Caffeine is on, and over the lock" : Settings.screensaverWhen === "always" ? "Before the dim, with Caffeine, and over the lock" : "Never"
            Segmented {
                options: [{ id: "always", label: "Always" }, { id: "caffeine", label: "With Caffeine" }, { id: "off", label: "Off" }]
                current: Settings.screensaverWhen
                onPicked: id => Settings.set("screensaverWhen", id)
            }
        }
        SettingsRow {
            key: "screensaverMins"
            label: "After"
            detail: Idle.saverAllowed && Idle.saverAfter < Settings.screensaverMins * 60 ? "Comes " + Idle.saverAfterText + " in, with the dim" : ""
            Segmented {
                options: [1, 2, 3, 5, 10].map(n => ({ id: String(n), label: n + " min" }))
                current: String(Settings.screensaverMins)
                onPicked: id => Settings.set("screensaverMins", Number(id))
            }
        }
        SettingsRow {
            key: "lockSaverMins"
            label: "On the lock screen"
            visible: Settings.screensaverWhen !== "off"
            detail: Idle.steps.lockSaver > 0 ? "After " + Idle.lockSaverText + " untouched; screens off after " + Idle.lockedOffText
                : Settings.lockSaverMins > 0 && Idle.steps.lockedOff > 0 ? "Screens go off first, after " + Idle.lockedOffText : ""
            Segmented {
                options: [{ id: "2", label: "2 min" }, { id: "5", label: "5 min" }, { id: "10", label: "10 min" }, { id: "30", label: "30 min" }, { id: "0", label: "Never" }]
                current: String(Settings.lockSaverMins)
                onPicked: id => Settings.set("lockSaverMins", Number(id))
            }
        }
        SettingsRow {
            key: "screensaverLongMins"
            label: "Then go dark"
            detail: Settings.screensaverLongMins <= 0 ? "Stays until you come back"
                : Idle.saverLong.action === "screens" ? "Screens turn off first, " + Idle.saverLongText + " in"
                : Idle.saverLong.action === "none" ? "The screen locks first"
                : "A dim clock on black after " + Idle.saverLongText
            Segmented {
                options: [{ id: "30", label: "30 min" }, { id: "60", label: "1 h" }, { id: "120", label: "2 h" }, { id: "0", label: "Never" }]
                current: String(Settings.screensaverLongMins)
                onPicked: id => Settings.set("screensaverLongMins", Number(id))
            }
        }
        SettingsRow {
            visible: Battery.present
            key: "screensaverBattery"
            label: "On battery"
            detail: Settings.screensaverBattery === "off" ? "The screens dim, then turn off"
                : Settings.screensaverBattery === "same" ? "Uses more battery"
                : "Your wallpaper, still"
            Segmented {
                options: [{ id: "still", label: "Still" }, { id: "same", label: "As on power" }, { id: "off", label: "Off" }]
                current: Settings.screensaverBattery
                onPicked: id => Settings.set("screensaverBattery", id)
            }
        }
        SettingsRow {
            key: "screensaverStyle"
            label: "Look"; detail: Settings.screensaverStyle === "dusk" ? "A dusk sky with drifting petals"
                : Settings.screensaverStyle === "borealis" ? "Northern lights over a night sky"
                : Settings.screensaverStyle === "night" ? "A dark film on your screen"
                : Settings.screensaverStyle === "live" ? "Your live wallpaper, full screen"
                : Settings.screensaverStyle === "flow" ? "Your accent color, slowly drifting"
                : Settings.screensaverStyle === "photos" ? "Your pictures, one at a time"
                : "Your wallpaper, still, with the time"
            Segmented {
                options: [{ id: "dusk", label: "Dusk" }, { id: "borealis", label: "Borealis" }, { id: "night", label: "Night" }, { id: "live", label: "Live" }, { id: "still", label: "Still" }, { id: "photos", label: "Photos" }, { id: "flow", label: "Flow" }]
                current: Settings.screensaverStyle
                onPicked: id => Settings.set("screensaverStyle", id)
            }
        }
        SettingsRow {
            key: "screensaverPhotoMins"
            visible: Settings.screensaverStyle === "photos"
            label: "Change photo"; detail: "Each one fades into the next, slowly"
            Segmented {
                options: [1, 5, 15, 30].map(n => ({ id: String(n), label: n + " min" }))
                current: String(Settings.screensaverPhotoMins)
                onPicked: id => Settings.set("screensaverPhotoMins", Number(id))
            }
        }
        SettingsRow {
            key: "screensaverFolder"
            visible: Settings.screensaverStyle === "photos"
            label: "Photos from"
            detail: Settings.screensaverFolder ? Settings.screensaverFolder.replace(/^.*\//, "") : "Your theme's wallpapers"
            Button { height: Theme.sp(30); size: Theme.tSub; text: "Theme wallpapers"; visible: Settings.screensaverFolder !== ""; onClicked: Settings.set("screensaverFolder", "") }
        }
        SettingsRow {
            key: "screensaverClip"
            visible: Settings.screensaverStyle === "night"
            label: "Film"; detail: "Ambient clips"
            Row {
                spacing: Theme.s2
                Segmented {
                    readonly property var builtIn: [{ id: "smoke-soft", label: "Smoke" }, { id: "aurora", label: "Aurora" }, { id: "stars-lake", label: "Stars" }]
                    readonly property string activeClip: Settings.screensaverClip
                    options: !activeClip || builtIn.some(o => o.id === activeClip) ? builtIn
                        : [...builtIn, { id: activeClip, label: activeClip.replace(/^\d+-/, "").replace(/-/g, " ").replace(/\b\w/g, c => c.toUpperCase()) }]
                    current: activeClip
                    onPicked: id => Settings.set("screensaverClip", id)
                }
                Button {
                    height: Theme.sp(30); size: Theme.tSub; text: "More…"
                    onClicked: { Island.themeMode = "saver"; Island.open("theme", Island.screen, Island.via); }
                }
            }
        }
        SettingsRow {
            key: "screensaverEvent"
            label: "Next event"
            detail: Settings.screensaverEvent === "off" ? "Not shown"
                : Settings.screensaverEvent === "time" ? "When it starts, never its name"
                : Settings.notifPrivacy === "always" ? "When it starts: Message privacy hides names"
                : Settings.notifPrivacy === "never" ? "Its name, on the lock screen too"
                : "Its name; over the lock, only when it starts"
            Segmented {
                options: [{ id: "title", label: "Name" }, { id: "time", label: "Time only" }, { id: "off", label: "Off" }]
                current: Settings.screensaverEvent
                onPicked: id => Settings.set("screensaverEvent", id)
            }
        }
        SettingsRow {
            key: "lockClockColor"
            label: "Lock screen clock colour"
            detail: Settings.lockClockColor === "theme" ? "Your accent: a soft tint, or deep ink on a bright wallpaper"
                : Settings.lockClockColor === "crisp" ? "Warm white, or dark ink on a bright wallpaper"
                : "Tinted from your wallpaper, always readable"
            Segmented {
                options: [{ id: "auto", label: "Auto" }, { id: "theme", label: "Theme" }, { id: "crisp", label: "Crisp" }]
                current: Settings.lockClockColor
                onPicked: id => Settings.set("lockClockColor", id)
            }
        }
        SettingsRow {
            key: "screensaverPulse"
            label: "Music pulse"; detail: "A quiet ring while music plays"
            Toggle { on: Settings.screensaverPulse; onToggled: Settings.set("screensaverPulse", !Settings.screensaverPulse) }
        }
        SettingsRow {
            label: "Preview"; detail: "Any input ends it"
            Button { height: Theme.sp(30); size: Theme.tSub; text: "Start now"; onClicked: { Island.close(); Quickshell.execDetached([settings.kuwai, "screensaver", "start"]); } }
        }
    }
    SettingsGroup {
        title: "Wallpaper"
        SettingsRow {
            key: "wallTransition"
            label: "Wallpaper change"
            detail: Settings.wallTransition === "shards" ? "Arrives in pieces from the island"
                  : Settings.wallTransition === "glass" ? "Grows from the island behind glass"
                  : Settings.wallTransition === "contour" ? "Its lines draw in, then it fills"
                  : Settings.wallTransition === "sweep" ? "A frosted light sweeps across"
                  : Settings.wallTransition === "fluted" ? "Opens through reeded glass"
                  : "Reeds for a theme, a light sweep for a wallpaper"
            Segmented {
                options: [{ id: "auto", label: "Auto" }, { id: "shards", label: "Pieces" }, { id: "contour", label: "Lines" }, { id: "glass", label: "Glass" }, { id: "sweep", label: "Sweep" }, { id: "fluted", label: "Reeds" }]
                current: Settings.wallTransition
                onPicked: id => Settings.set("wallTransition", id)
            }
        }
        SettingsRow {
            key: "wallDayNight"
            label: "Day/night"
            detail: "Change the theme’s wallpaper at sunrise and sunset"
            Toggle { on: Settings.wallDayNight; onToggled: Settings.set("wallDayNight", !Settings.wallDayNight) }
        }
    }
    SettingsGroup {
        title: "Live wallpaper"
        SettingsRow {
            visible: Battery.present
            key: "liveOnBattery"
            label: "Keep playing on battery"; detail: "Off saves power"
            Toggle { on: Settings.liveOnBattery; onToggled: Settings.set("liveOnBattery", !Settings.liveOnBattery) }
        }
        SettingsRow {
            key: "pondFps"
            label: "Koi pond frame rate"
            detail: Settings.pondFps === 60 ? "Smoothest, about twice the power"
                  : "About half the power of 60"
            Segmented {
                options: [{ id: "30", label: "30" }, { id: "60", label: "60" }]
                current: String(Settings.pondFps)
                onPicked: id => Settings.set("pondFps", Number(id))
            }
        }
    }
}
