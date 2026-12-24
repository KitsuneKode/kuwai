import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui
import qs.services

Column {
    id: appCol
    spacing: 18
    SettingsGroup {
        title: "Look"
        SettingsRow {
            key: "appearance"
            label: "Appearance"
            detail: Settings.appearance !== "auto" ? "The lock and login screens stay dark"
                : "Light by day, dark by night · " + (Theme.wantsLight ? "light" : "dark") + " now"
            Segmented {
                options: [{ id: "dark", label: "Dark" }, { id: "light", label: "Light" }, { id: "auto", label: "Time of day" }]
                current: Settings.appearance
                onPicked: id => Settings.set("appearance", id)
            }
        }
        SettingsRow {
            key: "motionFeel"
            label: "Movement"
            detail: Theme.reduceMotion ? "Reduce motion is on, so nothing moves"
                : Settings.motionFeel === "calm" ? "Panels and windows glide and stop softly"
                : Settings.motionFeel === "lively" ? "Panels and windows spring a little past and back" : "Quick, with a soft stop"
            Segmented {
                enabled: !Theme.reduceMotion
                label: "Movement"
                options: [{ id: "calm", label: "Calm" }, { id: "natural", label: "Natural" }, { id: "lively", label: "Lively" }]
                current: Settings.motionFeel
                onPicked: id => Settings.set("motionFeel", id)
            }
        }
        SettingsRow {
            key: "windowCorners"
            label: "Window corners"
            detail: "One continuous curve, like the notch"
            Segmented {
                label: "Window corners"
                options: [{ id: "slight", label: "Slight" }, { id: "medium", label: "Medium" }, { id: "round", label: "Round" }]
                current: Settings.windowCorners
                onPicked: id => Settings.set("windowCorners", id)
            }
        }
        SettingsRow {
            key: "dimWindows"
            label: "Dim other windows"
            detail: "The window you use stands out a little. Video players stay bright"
            Toggle {
                label: "Dim other windows"
                on: Settings.dimWindows
                onToggled: Settings.set("dimWindows", !Settings.dimWindows)
            }
        }
    }
    SettingsGroup {
        title: "Typography"
        SettingsRow {
            key: "fontProfile"
            label: "Font"
            detail: Settings.fontProfile === "auto" ? "Auto · using " + Fonts.profileLabel : "Interface typeface"
            Segmented {
                options: [
                    { id: "auto", label: "Auto" },
                    { id: "sf-rounded", label: "SF Rounded", disabled: !Fonts.hasSfRoundedProfile },
                    { id: "sf", label: "SF", disabled: !Fonts.hasSf },
                    { id: "geist", label: "Geist" },
                    { id: "inter", label: "Inter", disabled: Fonts.interFamily === "" },
                    { id: "system", label: "System" }]
                current: Settings.fontProfile
                onPicked: id => Settings.set("fontProfile", id)
            }
        }
        SettingsRow {
            key: "textRendering"
            label: "Text rendering"
            detail: Settings.textRendering === "adaptive" ? "Strengthen small labels up to 12 physical pixels"
                : Settings.textRendering === "smooth" ? "Keep the natural shape of letters" : "Align letters vertically to the pixel grid"
            Segmented {
                options: [{ id: "standard", label: "Standard" }, { id: "adaptive", label: "Adaptive" }, { id: "smooth", label: "Smooth" }]
                current: Settings.textRendering
                onPicked: id => Settings.set("textRendering", id)
            }
        }
        SettingsRow {
            key: "clockFont"
            label: "Clock"
            detail: Settings.clockFont === "auto" ? "Auto · using " + Fonts.clockLabel : "Island and lock screen numerals"
            Segmented {
                options: [
                    { id: "auto", label: "Auto" },
                    { id: "sf-rounded", label: "Rounded", disabled: !Fonts.hasSfRounded },
                    { id: "geist", label: "Geist" },
                    { id: "sf-display", label: "Display", disabled: !Fonts.hasSfDisplay }]
                current: Settings.clockFont
                onPicked: id => Settings.set("clockFont", id)
            }
        }
        SettingsRow {
            key: "monoFont"
            label: "Monospace"
            detail: Settings.monoFont === "auto" ? "Auto · using " + Fonts.monoLabel : "Code, paths and terminals"
            Segmented {
                options: [
                    { id: "auto", label: "Auto" },
                    { id: "sf-mono", label: "SF Mono", disabled: !Fonts.hasMono("sf-mono") },
                    { id: "geist-mono", label: "Geist" },
                    { id: "monolisa", label: "MonoLisa", disabled: !Fonts.hasMono("monolisa") },
                    { id: "dank-mono", label: "Dank Mono", disabled: !Fonts.hasMono("dank-mono") },
                    { id: "jetbrains", label: "JetBrains", disabled: !Fonts.hasMono("jetbrains") },
                    { id: "maple", label: "Maple", disabled: !Fonts.hasMono("maple") },
                    { id: "iosevka", label: "Iosevka", disabled: !Fonts.hasMono("iosevka") }]
                current: Settings.monoFont
                onPicked: id => Settings.set("monoFont", id)
            }
        }
        SettingsRow {
            key: "appsUseKuwaiFonts"
            label: "Apps use kuwai’s fonts"
            detail: "Apps and browsers match these fonts"
            Toggle {
                on: Settings.appsUseKuwaiFonts
                onToggled: Settings.set("appsUseKuwaiFonts", !on)
            }
        }
        SettingsRow {
            key: "appsFontRendering"
            label: "App font smoothing"
            detail: Settings.appsUseKuwaiFonts ? "Use grayscale and light hinting. Reopen apps to see changes."
                : "Turn on Apps use kuwai’s fonts to adjust smoothing"
            Toggle {
                enabled: Settings.appsUseKuwaiFonts
                label: "App font smoothing"
                on: Settings.appsFontRendering === "grayscale-slight"
                onToggled: Settings.set("appsFontRendering", on ? "preserve" : "grayscale-slight")
            }
        }
    }
    SettingsAppsFollowSection {}
}
