pragma Singleton

// The Settings panel's pages and the words that find them, so the launcher
// can open Settings on the right page ("idle", "screensaver", "24-hour").
// (No braces before the pragma: Quickshell's scanner stops at the first.)

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "settingsSearch.js" as Find
import "../config/settingsSchema.js" as Contract

Singleton {
    id: root
    readonly property var sections: [
        { id: "account", keys: "account user profile picture photo avatar face name full name password change login keyring fingerprint fprint touch enrol enroll auto-login automatic login groups docker wheel admin administrator home folder disk", label: "Account", glyph: "\u{f0009}", tint: Theme.gray },
        { id: "bar", keys: "top bar waybar notch shape workspaces at rest battery signal music weather hover delay now playing", label: "Bar & Island", glyph: "\u{f1513}", tint: Theme.blue },
        { id: "clock", keys: "clock 24-hour time seconds date", label: "Clock & Date", glyph: "\u{f0954}", tint: Theme.orange },
        { id: "notifs", keys: "notifications do not disturb dnd focus toast where they appear clear seen", label: "Notifications", glyph: "\u{f009a}", tint: Theme.red },
        { id: "assistant", keys: "assistant ai agent opt in local ollama diagnose crash", label: "Assistant", glyph: "\u{f06a9}", tint: Theme.indigo },
        { id: "appearance", keys: "appearance typography font typeface ui clock mono geist sf inter text", label: "Appearance", glyph: "\u{f03d8}", tint: Theme.blue },
        { id: "motion", keys: "reduce motion animation accessibility contrast transparency text size larger bigger", label: "Accessibility & Motion", glyph: "\u{f0e7d}", tint: Theme.purple },
        { id: "keyboard", keys: "keyboard layout language input method ime fcitx ibus switch layouts typing function keys f7 f8 f10 fn", label: "Keyboard", glyph: "\u{f030c}", tint: Theme.gray },
        { id: "shortcuts", keys: "shortcuts keys keybindings keybinds hotkeys bind rebind chord change reset default super", label: "Shortcuts", glyph: "\u{f0633}", tint: Theme.gray },
        { id: "pointer", keys: "mouse trackpad touchpad pointer speed acceleration natural scrolling tap to click scroll", label: "Mouse & Trackpad", glyph: "\u{f037d}", tint: Theme.gray },
        { id: "displays", keys: "displays screens monitors scale resolution refresh rate hz hidpi", label: "Displays", glyph: "\u{f0379}", tint: Theme.blue },
        { id: "island", keys: "island style minimal hidden everything reveal approach proximity quick switch caffeine meetings record calls transcript voxtype", label: "Island Behaviour", glyph: "\u{f0741}", tint: Theme.orange },
        { id: "dictation", keys: "dictation voice speech dictate microphone mic warm listen queue takes live words field preedit cleanup tidy offline studio learning corrections vocabulary speed delivered restart voxtype shuush", label: "Dictation", glyph: "\u{f036c}", tint: Theme.pink },
        { id: "sound", keys: "sound audio output outputs speakers headphones iem dac bluetooth earbuds hdmi priority order best first eq equalizer preset volume limit loud safe connect ask always never codec", label: "Sound", glyph: "\u{f057e}", tint: Theme.red },
        { id: "workspaces", keys: "workspaces screens monitors desktops pills keys", label: "Workspaces", glyph: "\u{f0570}", tint: Theme.indigo },
        { id: "power", keys: "power idle dim lock screen off sleep battery hypridle suspend caffeine music performance mode profile balanced saver fn+q docked gpu graphics nvidia intel", label: "Power & Idle", glyph: "\u{f0425}", tint: Theme.green },
        { id: "saver", keys: "screensaver dusk live wallpaper still battery", label: "Screensaver", glyph: "\u{f1104}", tint: Theme.indigo },
        { id: "time", keys: "reminders alarms wake notes pomodoro focus timer", label: "Reminders & Alarms", glyph: "\u{f0020}", tint: Theme.orange },
        { id: "clipboard", keys: "clipboard pins history secrets", label: "Clipboard", glyph: "\u{f014c}", tint: Theme.cyan },
        { id: "updates", keys: "software update aur flatpak check packages", label: "Software Update", glyph: "\u{f06b0}", tint: Theme.green },
        { id: "about", keys: "about restart version shell", label: "About", glyph: "\u{f02fd}", tint: Theme.gray }
    ]
    // The panel's page Components, in sections' order (SettingsPanel's Loader).
    readonly property var pages: ({ accountPage: "account", barPage: "bar", clockPage: "clock", notifPage: "notifs", assistantPage: "assistant", appearancePage: "appearance", motionPage: "motion", keyboardPage: "keyboard", shortcutsPage: "shortcuts", pointerPage: "pointer", displaysPage: "displays", islandRestPage: "island", dictationPage: "dictation", soundPage: "sound", workspacesPage: "workspaces", powerPage: "power", saverPage: "saver", timePage: "time", clipboardPage: "clipboard", updatesPage: "updates", aboutPage: "about" })
    readonly property var rows: Contract.rows(Settings.schema)
    // Rows and pages matching every word of q, best first:
    // [{ section, row: { label, detail, group } | null }] (the Settings search).
    function find(q, limit) { return Find.search(sections, rows, q, limit); }
    // Pages whose label or words match every word of q, best first.
    function search(q) {
        const words = String(q || "").toLowerCase().trim().split(/\s+/).filter(w => w.length > 1);
        if (!words.length) return [];
        return sections.map(x => {
            const hay = (x.label + " " + x.keys).toLowerCase();
            if (!words.every(w => hay.includes(w))) return null;
            return { section: x, score: words.reduce((n, w) => n + (x.label.toLowerCase().includes(w) ? 3 : 1), 0) };
        }).filter(Boolean).sort((a, b) => b.score - a.score).map(r => r.section);
    }
}
