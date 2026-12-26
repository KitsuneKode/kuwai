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
import "settingsPlaces.mjs" as Places

Singleton {
    id: root
    readonly property var sections: [
        { id: "account", keys: "account user profile avatar name password login keyring fingerprint fprint enrol enroll auto-login automatic groups docker wheel admin administrator home folder disk", label: "Account", glyph: "user-circle" },
        { id: "appearance", keys: "look typography font typeface dark light theme mono geist sf inter text rendering", label: "Appearance", glyph: "palette", group: "Look" },
        { id: "lock", keys: "lock locked locking face clock wallpaper blur", label: "Lock Screen", glyph: "lock-key" },
        { id: "saver", keys: "screensaver wallpaper live dusk still photos film", label: "Screensaver & Wallpaper", glyph: "monitor-play" },
        { id: "island", keys: "island behaviour top bar waybar notch shape style minimal hidden everything reveal approach pills hover weather now playing record recording", label: "Island", glyph: "pill", group: "Desktop" },
        { id: "notifs", keys: "notifications toast where they appear clear seen private away recap", label: "Notifications", glyph: "bell" },
        { id: "launcher", keys: "launcher clipboard pins history secrets search web", label: "Launcher & Clipboard", glyph: "magnifying-glass" },
        { id: "agents", keys: "agents providers accounts coding claude codex chatgpt cursor grok opencode antigravity kiro devin muse pi fx factory gemini copilot usage limits budget assistant ai local ollama diagnose crash", label: "Agents & Assistant", glyph: "code" },
        { id: "displays", keys: "displays screens monitors workspaces desktops scale resolution refresh rate hz hidpi dim brightness", label: "Displays & Workspaces", glyph: "monitor", group: "Devices" },
        { id: "sound", keys: "sound audio output outputs speakers headphones iem dac bluetooth earbuds hdmi priority order best first eq equalizer preset volume limit loud safe connect codec", label: "Sound", glyph: "speaker-high" },
        { id: "keyboard", keys: "keyboard layout language input method ime fcitx ibus switch layouts typing function keys f7 f8 f10 fn repeat mac command starter", label: "Keyboard", glyph: "keyboard" },
        { id: "shortcuts", keys: "shortcuts keys keybindings keybinds hotkeys bind rebind chord change reset default super", label: "Shortcuts", glyph: "command" },
        { id: "pointer", keys: "mouse trackpad touchpad pointer speed acceleration natural scrolling tap to click scroll gestures swipe pinch palm rejection drag wheel tilt thumb buttons hot corners middle paste", label: "Mouse & Trackpad", glyph: "mouse" },
        { id: "dictation", keys: "dictation voice typing speech dictate microphone mic warm listen queue takes live words preedit cleanup tidy offline studio learning corrections vocabulary restart voxtype shuush meetings calls transcript", label: "Dictation & Meetings", glyph: "microphone" },
        { id: "time", keys: "clock time date 24-hour seconds reminders alarms wake notes pomodoro focus timer breaks bedtime wellbeing", label: "Time & Alarms", glyph: "alarm", group: "System" },
        { id: "motion", keys: "accessibility reduce motion animation contrast transparency text size larger bigger seeing", label: "Accessibility", glyph: "person-arms-spread" },
        { id: "power", keys: "power idle dim lock screen off sleep battery hypridle suspend caffeine performance mode profile balanced saver fn+q docked gpu graphics nvidia intel gaming game lid startup autostart start login memory", label: "Power & Idle", glyph: "power" },
        { id: "updates", keys: "software update aur flatpak check packages", label: "Software Update", glyph: "arrow-circle-up" },
        { id: "about", keys: "about restart version shell hardware cpu processor gpu graphics nvidia gsp displays ddc backup backups snapshot restore machine profile export import reset settings secrets keys ssh security privacy suite apps install luciole file manager efibootmgr hyprsunset reaper shiori kura shuush palettes colours web app webapp webapps pwa site sites doctor diagnostics health check", label: "About", glyph: "info" }
    ]
    readonly property var moved: ({ bar: "island", clock: "time", workspaces: "displays", clipboard: "launcher", assistant: "agents", input: "pointer" })
    function page(id) { return moved[id] || id; }
    readonly property var pages: ({ accountPage: "account", appearancePage: "appearance", lockPage: "lock", saverPage: "saver", islandPage: "island", notifPage: "notifs", launcherPage: "launcher", agentsPage: "agents", displaysPage: "displays", soundPage: "sound", keyboardPage: "keyboard", shortcutsPage: "shortcuts", pointerPage: "pointer", dictationPage: "dictation", timePage: "time", motionPage: "motion", powerPage: "power", updatesPage: "updates", aboutPage: "about" })
    property bool hasTrackpad: false
    property bool hasLid: false
    function readInputs() { if (!inputs.running) inputs.running = true; }
    Process {
        id: inputs
        command: [Paths.bin + "/kuwai-doctor", "--inputs"]
        stdout: StdioCollector {
            onStreamFinished: {
                let devices = null;
                try { devices = JSON.parse(text); } catch (e) {}
                if (!devices) return;
                root.hasTrackpad = devices.touchpads > 0;
                root.hasLid = devices.lid === true;
            }
        }
    }
    readonly property var rows: Contract.rows(Settings.schema)
    readonly property var searched: sections.concat(Places.sections)
    function openPlace(go) {
        const [panel, where] = go;
        if (panel === "controls") { if (where === "sound") Notifs.toggleCenter("sound", "key"); else Notifs.openControls(where, "key"); }
        else if (panel === "theme") Island.themes(where);
        else if (panel === "launcher") Island.openWith(where);
        else if (panel === "clipboard") Clipboard.toggle("all");
        else if (panel === "calendar") Island.openCalendar(where);
        else Island.open(panel, Island.screen, "key");
    }
    readonly property bool hasBattery: Battery.present
    readonly property bool hasChargeLimit: Battery.present && Battery.limit.supported
    readonly property bool hasModes: PowerMode.available
    readonly property bool hasNvidia: !!PowerMode.gpu.nvidiaPci
    readonly property bool hasBothGpus: hasNvidia && !!PowerMode.gpu.integrated
    readonly property bool hasVpns: NetExtras.vpns.length > 0
    readonly property bool hasPrinters: NetExtras.printers.length > 0
    readonly property var offered: rows.filter(isHere)
    readonly property var everything: offered.concat(Places.rows.filter(isHere))
    function isHere(r) {
        if (r.group === "Trackpad" || r.group === "Trackpad gestures") return hasTrackpad;
        if (r.group === "On battery" || ["powerBattery", "screensaverBattery", "liveOnBattery"].includes(r.key)) return hasBattery && (r.group !== "Performance" || hasModes);
        if (r.group === "Performance") return hasModes;
        return ({ "Drawn by": hasBothGpus, "NVIDIA GPU": hasNvidia, "VPN": hasVpns, "Printers": hasPrinters, "Stop charging at 80%": hasChargeLimit })[r.label] ?? true;
    }
    // Rows and pages matching every word of q, best first:
    // [{ section, row: { label, detail, group } | null }] (the Settings search).
    function find(q, limit) {
        if (String(q).trim().toLowerCase() !== "changed") return Find.search(searched, everything, q, limit);
        const keys = Settings.changedOn("");
        return offered.filter(r => keys.indexOf(r.key) >= 0).map(r => ({ section: sections.find(s => s.id === r.page), row: r })).filter(r => r.section);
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
