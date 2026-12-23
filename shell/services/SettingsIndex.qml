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
        { id: "account", keys: "account user profile picture photo avatar face name full name password change login keyring fingerprint fprint touch enrol enroll auto-login automatic login groups docker wheel admin administrator home folder disk", label: "Account", glyph: "user-circle" },
        { id: "bar", keys: "top bar waybar notch shape workspaces at rest battery signal music weather hover delay now playing", label: "Bar & Island", glyph: "pill" },
        { id: "clock", keys: "clock 24-hour time seconds date", label: "Clock & Date", glyph: "clock" },
        { id: "notifs", keys: "notifications toast where they appear clear seen", label: "Notifications", glyph: "bell" },
        { id: "agents", keys: "agents providers accounts coding claude codex cursor grok opencode antigravity kiro devin muse pi fx factory gemini copilot hide show turn off disable usage limits", label: "Agents", glyph: "code" },
        { id: "assistant", keys: "assistant ai agent opt in local ollama diagnose crash", label: "Assistant", glyph: "robot" },
        { id: "appearance", keys: "appearance typography font typeface ui clock mono geist sf inter text", label: "Appearance", glyph: "palette" },
        { id: "motion", keys: "reduce motion animation accessibility contrast transparency text size larger bigger", label: "Accessibility & Motion", glyph: "person-arms-spread" },
        { id: "keyboard", keys: "keyboard layout language input method ime fcitx ibus switch layouts typing function keys f7 f8 f10 fn", label: "Keyboard", glyph: "keyboard" },
        { id: "shortcuts", keys: "shortcuts keys keybindings keybinds hotkeys bind rebind chord change reset default super", label: "Shortcuts", glyph: "command" },
        { id: "pointer", keys: "mouse trackpad touchpad pointer speed acceleration natural scrolling tap to click scroll", label: "Mouse & Trackpad", glyph: "mouse" },
        { id: "input", keys: "trackpad mouse keys gestures swipe pinch palm rejection tap drag scroll wheel notch thumb buttons hot corners mac command starter", label: "Trackpad, mouse & keys", glyph: "hand-swipe-right" },
        { id: "displays", keys: "displays screens monitors scale resolution refresh rate hz hidpi", label: "Displays", glyph: "monitor" },
        { id: "island", keys: "island style minimal hidden everything reveal approach proximity quick switch caffeine meetings record calls transcript voxtype", label: "Island Behaviour", glyph: "hand-tap" },
        { id: "dictation", keys: "dictation voice speech dictate microphone mic warm listen queue takes live words field preedit cleanup tidy offline studio learning corrections vocabulary speed delivered restart voxtype shuush", label: "Dictation", glyph: "microphone" },
        { id: "sound", keys: "sound audio output outputs speakers headphones iem dac bluetooth earbuds hdmi priority order best first eq equalizer preset volume limit loud safe connect ask always never codec", label: "Sound", glyph: "speaker-high" },
        { id: "workspaces", keys: "workspaces screens monitors desktops pills keys", label: "Workspaces", glyph: "squares-four" },
        { id: "power", keys: "power idle dim lock screen off sleep battery hypridle suspend caffeine music performance mode power mode profile balanced saver fn+q docked gpu graphics nvidia intel gaming game background services pause dictation", label: "Power & Idle", glyph: "power" },
        { id: "saver", keys: "screensaver dusk live wallpaper still battery lock screen clock colour color tint", label: "Screensaver", glyph: "monitor-play" },
        { id: "time", keys: "reminders alarms wake notes pomodoro focus timer", label: "Reminders & Alarms", glyph: "alarm" },
        { id: "clipboard", keys: "clipboard pins history secrets", label: "Clipboard", glyph: "clipboard" },
        { id: "updates", keys: "software update aur flatpak check packages", label: "Software Update", glyph: "arrow-circle-up" },
        { id: "about", keys: "about restart version shell hardware cpu processor gpu graphics nvidia gsp displays ddc backup backups snapshot restore machine profile export secrets keys ssh security privacy suite apps install luciole file manager efibootmgr hyprsunset reaper shiori kura shuush palettes colours web app webapp webapps pwa site sites doctor diagnostics health check", label: "About", glyph: "info" }
    ]
    // The panel's page Components, in sections' order (SettingsPanel's Loader).
    readonly property var pages: ({ accountPage: "account", barPage: "bar", clockPage: "clock", notifPage: "notifs", agentsPage: "agents", assistantPage: "assistant", appearancePage: "appearance", motionPage: "motion", keyboardPage: "keyboard", shortcutsPage: "shortcuts", pointerPage: "pointer", inputPage: "input", displaysPage: "displays", islandRestPage: "island", dictationPage: "dictation", soundPage: "sound", workspacesPage: "workspaces", powerPage: "power", saverPage: "saver", timePage: "time", clipboardPage: "clipboard", updatesPage: "updates", aboutPage: "about" })
    property bool hasTrackpad: false
    property bool hasLid: false
    function readInputs() { if (!inputs.running) inputs.running = true; }
    Process {
        id: inputs
        command: [Paths.bin + "/kuwai-doctor", "--inputs"]
        stdout: StdioCollector {
            onStreamFinished: {
                let devices = {};
                try { devices = JSON.parse(text); } catch (e) {}
                root.hasTrackpad = devices.touchpads > 0;
                root.hasLid = devices.lid === true;
            }
        }
    }
    readonly property var rows: Contract.rows(Settings.schema)
    // Rows and pages matching every word of q, best first:
    // [{ section, row: { label, detail, group } | null }] (the Settings search).
    function find(q, limit) {
        return Find.search(sections, rows.filter(r => {
            if (r.group === "Trackpad") return hasTrackpad;
            if (!Battery.present && (r.group === "On battery" || ["powerBattery", "screensaverBattery", "liveOnBattery"].includes(r.key))) return false;
            if (r.page !== "power") return true;
            if (r.group === "Performance") return PowerMode.available;
            if (r.label === "Drawn by") return !!PowerMode.gpu.integrated && !!PowerMode.gpu.nvidiaPci;
            if (r.label === "NVIDIA GPU") return !!PowerMode.gpu.nvidiaPci;
            return true;
        }), q, limit);
    }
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
