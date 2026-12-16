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
    }
}
