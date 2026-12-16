// The launcher, grown out of the island (Super+A; replaces rofi's app
// finder). One field, one list: apps, open windows, kuwai's own actions
// and a calculator, ranked by the clipboard's fuzzy matcher and by how often
// and how lately you used each (frecency). Empty, it shows what you use most.
//
//   ⌕  term│
//   ▣ Kitty              Terminal                     ↵
//   ▣ Kitty — ~/Projects  Window
//   = 1.5 × 4  → 6        Copy
//
// Modes, by their first character: = calculator (math, units, currencies),
// : emoji, ; glyphs, ! processes and ports (vicinae's Kill Process / Kill
// Port: what's using the most, end one, free a port), > every mode and action.
// Keys: type to search, ↑↓ (or ⌃J ⌃K, ⌃N ⌃P, Tab) choose, ↵ open, Esc close.
// Uses: ~/.local/state/kuwai/launcher.json (counts and times, nothing else).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "../../services/links.mjs" as Links
import "../../services/calc.js" as Calc
import "../../services/sizes.mjs" as Sizes
import "../../services/procrows.mjs" as ProcRows
import "../../services/appmatch.mjs" as AppMatch
import "../../services/keynav.mjs" as Nav
import "../../services/switcher.mjs" as Windows
import "../../services/calcTape.mjs" as CalcTape
import "../../services/readline.mjs" as Readline
import "../../services/symbols.mjs" as Symbols
import "../../services/kuraClient.mjs" as K
import "../../services/launcherSearch.mjs" as WebSearch
import "launcherModes.mjs" as Modes
import "launcher"

FocusScope {
    id: launcher
    focus: true

    property string query: ""
    readonly property bool showing: Island.panel === "launcher"
    onShowingChanged: if (!showing) {
        fileSoon.stop(); qalcSoon.stop(); pkgSoon.stop(); extSoon.stop(); procSoon.stop();
        if (holdPill) holdPill.end();
        holdForce = false;
    }
    property var tasks: []
    function taskRows(items, next, done) {
        const rows = items.map(it => {
            const pane = it.pane || {}, thread = it.t3 || {}, hook = it.hook || {};
            const project = pane.project || (thread.project !== "No project" && thread.project) || hook.project
                || String(pane.where || hook.cwd || "").split("/").filter(Boolean).pop() || "";
            const first = next && next.key === it.key;
            const status = it.word || "Working";
            const model = String(thread.model || hook.model || pane.model || "").slice(0, 96);
            return { kind: "task", key: it.key, priority: !!first, name: it.title || project || it.agent,
                sub: [status, project, it.agent, model].filter(Boolean).join(" · "), glyph: "\u{f0e7b}",
                also: "agent task project " + model.replace(/(\d)[-_](\d)/g, "$1.$2") + (first ? " return resume next away attention" : "") };
        });
        if (!next && done > 0) rows.unshift({ kind: "task", priority: true, name: "Review finished work",
            sub: done + (done === 1 ? " task finished" : " tasks finished") + " since you checked Agents",
            glyph: "\u{f0e7b}", also: "return resume next away attention" });
        return rows;
    }
    function returnToTask(key) {
        const screenName = Island.screen;
        const item = key && Agents.items.find(it => it.key === key);
        if (item) {
            Island.close();
            if (Agents.go(item)) return;
        }
        Island.open("agents", screenName, "key");
    }
    function workspaceContext(ws) {
        if (!ws || ws.id <= 0) return "";
        return ["workspace " + Windows.workspaceLabel(ws.id), ws.monitor && ws.monitor.name].filter(Boolean).join(" · ");
    }

    // ── Files (fd over your home), a moment after you stop typing ────────
    readonly property string home: Quickshell.env("HOME") || ""
    property var fileHits: []
    property int fileGen: 0
    onQueryChanged: {
        fileGen++;
        fileHits = [];
        if (!recalling) tapeSel = -1;
        if ((Modes.searchesFiles(query) || kuraAsk) && !webBang) fileSoon.restart(); else fileSoon.stop();
        if (hasQalc && !calcHit && Calc.looksLikeMath(calcQuery)) qalcSoon.restart();
        else { qalcSoon.stop(); qalcOut = ""; qalcFor = ""; }
    }
    Timer {
        id: fileSoon
        interval: Theme.durFast + Theme.s5
        onTriggered: {
            if (launcher.webBang || launcher.mode !== "search" || launcher.fileAsk.length < 2) return;
            if (!launcher.kuraDown && (!Kura.peekAnswered || launcher.kuraRows.length >= 3)) return;
            files.gen = ++launcher.fileGen;
            files.running = false;
            files.running = true;
        }
    }
    readonly property var kuraAsk: Modes.modeOf(query) === "search" && !webBang ? K.peekOf(query) : null
    readonly property bool kuraOnly: !!kuraAsk && kuraAsk.only
    readonly property string fileAsk: (kuraAsk ? kuraAsk.text : query).trim()
    readonly property bool kuraLive: Island.panel === "launcher" && !!kuraAsk
    readonly property bool kuraDown: Kura.phase === "missing" || Kura.phase === "error"
    readonly property var kuraRows: Kura.peekHits.slice(0, kuraOnly ? K.PEEK_MORE : K.PEEK_LIMIT)
        .map(h => K.launcherRow(h, launcher.home, Date.now()))
    readonly property var mergedFiles: kuraDown ? fileHits
        : K.mergeFileRows(kuraRows, kuraRows.length < 3 ? fileHits : [], kuraOnly ? K.PEEK_MORE : K.PEEK_LIMIT)
    readonly property var fileRows: {
        const jump = kuraRows.length > 0 ? K.shioriJumpRow(fileAsk, kuraRows.length) : null;
        return jump ? mergedFiles.concat([jump]) : mergedFiles;
    }
    onKuraLiveChanged: Qt.callLater(syncKura)
    onKuraAskChanged: Qt.callLater(syncKura)
    onKuraDownChanged: if (kuraDown && kuraAsk) fileSoon.restart()
    Connections {
        target: Kura
        function onPeekAnsweredChanged() {
            if (launcher.kuraLive && Kura.peekAnswered && launcher.kuraRows.length < 3 && launcher.fileAsk.length >= 2 && !launcher.fileHits.length)
                fileSoon.restart();
        }
        function onPeekHitsChanged() {
            if (launcher.kuraLive && Kura.peekAnswered && launcher.kuraRows.length < 3 && launcher.fileAsk.length >= 2 && !launcher.fileHits.length)
                fileSoon.restart();
        }
    }
    function syncKura() {
        if (kuraLive && kuraAsk) Kura.peek(kuraAsk.text, kuraAsk.only);
        else Kura.peekEnd();
    }
    Component.onDestruction: Kura.peekEnd()
    Process {
        id: files
        property int gen: 0
        command: ["sh", "-c", "cd \"$HOME\" && timeout 1.5 fd --hidden --ignore-case --max-results 8 --max-depth 6 --exclude node_modules --exclude .cache --exclude .git --exclude .local/share/Steam --exclude .npm --exclude .cargo --exclude .rustup -- \"$1\" 2>/dev/null", "sh", launcher.fileAsk]
        stdout: StdioCollector {
            onStreamFinished: {
                if (files.gen !== launcher.fileGen) return;
                launcher.fileHits = text.split("\n").filter(x => x).map(rel => {
                    const isDir = rel.endsWith("/");
                    const clean = rel.replace(/\/$/, "");
                    const cut = clean.lastIndexOf("/");
                    return { kind: "file", path: launcher.home + "/" + clean, dir: isDir, name: cut >= 0 ? clean.slice(cut + 1) : clean,
                             sub: "~/" + (cut >= 0 ? clean.slice(0, cut) : ""), glyph: isDir ? "\u{f024b}" : "\u{f0214}" };
                });
            }
        }
    }
    // Claude / Codex in the folder of the window you came from (bin/kuwai-agent).
    readonly property bool choosingModel: /^\s*>\s*models?(?:\s|$)/i.test(query)
    readonly property var agentModels: choosingModel && have.devin ? Modes.agentModels(Island.agentCatalog) : []
    readonly property bool needsCatalog: choosingModel && !!have.devin && Island.panel === "launcher"
    onNeedsCatalogChanged: if (needsCatalog) Island.listAgentModels()
    function agentHere(name, model) {
        const t = Hyprland.activeToplevel;
        const pid = t && t.lastIpcObject && t.lastIpcObject.pid ? String(t.lastIpcObject.pid) : "";
        Island.close();
        Apps.run([Paths.bin + "/kuwai-agent", name, pid, model || ""]);
    }
    property int current: 0
    // A length that holds text grows with Text size (at 200 % the rows ran into each other).
    readonly property int rowH: Theme.sp(50)
    // Seven rows at 100 %; as rows grow with Text size, fewer of them, so the
    // launcher stays the height the island can give it.
    readonly property int maxRows: Math.max(3, Math.floor(350 / rowH))
    readonly property int footH: Theme.sp(52)   // its hints grow with the text too

    // A fixed height: a launcher is used a hundred times a day, so it never
    // resizes under your typing (Raycast doesn't either).
    implicitWidth: Theme.panelM
    implicitHeight: 64 + maxRows * rowH + footH

    // ── Frecency (kept by the Island service, which outlives this panel) ─
    function frecency(id) { return Island.frecency(id); }
    function used(id) { Island.used(id); }
    function actionKey(a) { return "action:" + (a.was || a.name); }

    // ── Sources ──────────────────────────────────────────────────────────
    readonly property var apps: DesktopEntries.applications.values.filter(e => !e.noDisplay)
    readonly property var have: Island.launcherHave
    Component.onCompleted: Island.ensureLauncherCaps()
    readonly property var actions: [
        { name: "Lock screen", was: "Lock Screen", sub: "Lock now", glyph: "\u{f033e}", run: () => Island.lock(), keep: true },
        { name: "Restart", sub: "Hold to confirm in Power", also: "reboot computer", glyph: "\u{f0450}", run: () => Island.requestRestart(), keep: true },
        { name: "Power", sub: "Sleep, restart, shut down", glyph: "\u{f0425}", run: () => Qt.callLater(() => Island.open("power", Island.screen, "key")), keep: true },
        { name: "Settings", sub: "Bar, clock, notifications, motion", glyph: "\u{f0493}", run: () => Qt.callLater(() => Island.open("settings", Island.screen, "key")), keep: true },
        { name: "Themes", sub: "Switch the theme or the wallpaper", glyph: "\u{f03d8}", run: () => Qt.callLater(() => { Island.themeMode = "themes"; Island.open("theme", Island.screen, "key"); }), keep: true },
        { name: "System", sub: "CPU, memory by app, GPU, ports, game mode", also: "vitals", glyph: "\u{f0ee0}", run: () => Qt.callLater(() => Island.open("system", Island.screen, "key")), keep: true },
        { name: "Screen Time", sub: "Today and this week, by app", also: "usage time spent apps focus work", glyph: "\u{f0954}", run: () => Qt.callLater(() => Island.openSystem("screentime")), keep: true },
        { name: "Activity", sub: "Memory and CPU by app · stop an app", also: "task manager processes monitor", glyph: "\u{f0ee0}", run: () => Qt.callLater(() => Island.openSystem("activity")), keep: true },
        { name: "Keyboard shortcuts", was: "Keyboard Shortcuts", sub: "Every Hyprland and kuwai shortcut", glyph: "\u{f030c}", run: () => Qt.callLater(() => Island.open("keys", Island.screen, "key")), keep: true },
        { name: "Calendar", sub: "This month", glyph: "\u{f00ed}", run: () => Qt.callLater(() => Island.open("calendar", Island.screen, "key")), keep: true },
        { name: "Timers", sub: "Running timers · or type 10 min tea", also: "countdown stopwatch", glyph: "\u{f13ab}", run: () => Qt.callLater(() => Island.openCalendar("timers")), keep: true },
        { name: "Alarms", sub: "Set and turn off alarms · or type alarm 7am", also: "wake up", glyph: "\u{f0020}", run: () => Qt.callLater(() => Island.openCalendar("alarms")), keep: true },
        { name: "Reminders", sub: "What you asked to be told · or type remind me", also: "todo", glyph: "\u{f009e}", run: () => Qt.callLater(() => Island.openCalendar("reminders")), keep: true },
        { name: Timers.pomo ? "Stop the pomodoro" : "Pomodoro", sub: "25 min work · 5 min break · ×4, then 15", also: "focus timer", glyph: "\u{f051f}", run: () => Timers.pomo ? Timers.stopPomo() : Timers.startPomo() },
        { name: "Notes", sub: "Every note, searchable · or type note …", also: "notebook memo", glyph: "\u{f082e}", run: () => Qt.callLater(() => Notes.show("")) },
        { name: "Mission Control", sub: "Every workspace and window", also: "overview expose windows", glyph: "\u{f056e}", run: () => Qt.callLater(() => Island.overviewRequested()) },
        { name: "Meeting", sub: "Live transcript and past meetings", also: "call record transcript", glyph: "\u{f0849}", run: () => Qt.callLater(() => Meeting.openOn(Island.screen)), keep: true },
        { name: "Voice commands", sub: "What you can say while dictating", also: "dictation speech", glyph: "\u{f05cb}", run: () => Qt.callLater(() => Island.open("commands", Island.screen, "key")), keep: true },
        { name: "Assistant", sub: "Ask the local assistant", also: "ai chat", glyph: "\u{f167a}", run: () => Qt.callLater(() => Assistant.show()) },
        { name: "What’s new", sub: "This version of kuwai, and the tour", also: "welcome changelog tour", glyph: "\u{f1821}", run: () => Qt.callLater(() => Island.open("welcome", Island.screen, "key")), keep: true },
        { name: "Clipboard", sub: "History and pins", glyph: "\u{f014c}", run: () => Clipboard.toggle("all") },
        { name: "Screen recording", was: "Screen Recording", sub: "Choose a screen, audio and frame rate", glyph: "\u{f044a}", run: () => Clipboard.recordKey() },
        { name: "Screenshot", sub: "Pick an area or a window, then annotate", glyph: "\u{f0104}", run: () => Apps.run([Paths.bin + "/kuwai-shot", "area"]) },
        { name: "Screenshot OCR", sub: "Pick a region and copy its text", also: "ocr copy text extract read screen", glyph: "\u{f0104}", run: () => Apps.run([Paths.bin + "/kuwai-shot", "ocr"]) },
        { name: "Screenshot window", sub: "Capture the active window", also: "shot active window capture", glyph: "\u{f0104}", run: () => Apps.run([Paths.bin + "/kuwai-shot", "window"]) },
        { name: "Screenshot delay", sub: "Capture this monitor after 3 seconds", also: "delayed timer screenshot wait 3s", glyph: "\u{f0104}", run: () => Apps.run([Paths.bin + "/kuwai-shot", "delay"]) },
        { name: "Notifications", sub: "Notification center", glyph: "\u{f009a}", run: () => Notifs.toggleCenter("notifications", "key") },
        { name: "Choose agent model", need: "devin", sub: "Devin CLI · type >model to search", also: "opus astra neon", glyph: "\u{f06a9}", keep: true, run: () => launcher.enterMode(">model ") },
        ...["Claude", "Codex", "Devin", "Gemini", "OpenCode", "Aider"].map(label => ({
            name: label + " here", need: label.toLowerCase(), sub: "New agent in this folder",
            glyph: "\u{f06a9}", keep: true, run: () => launcher.agentHere(label.toLowerCase())
        })),
        { name: "Agents", sub: "Kitty panes and T3 threads", glyph: "\u{f0e7b}", run: () => Qt.callLater(() => Island.open("agents", Island.screen, "key")), keep: true },
        { name: "Agent usage", was: "Agent Usage", sub: "Account quotas and reset timers", glyph: "\u{f029a}", run: () => Qt.callLater(() => Island.open("usage", Island.screen, "key")), keep: true },
        { name: "Files (Shiori)", power: "files", sub: "Find a file by kind, source and date · or type f", also: "shiori kura find search documents pdf photos screenshots downloads", mark: "files", run: () => Qt.callLater(() => Island.open("kura", Island.screen, "key")), keep: true },
        { name: "Idle projects", was: "Idle Projects", sub: "Reclaimable build folders (Sweep)", glyph: "\u{f00e2}", run: () => Qt.callLater(() => Island.open("sweep", Island.screen, "key")), keep: true },
        { name: "Now Playing", sub: "Player, queue, and output", glyph: "\u{f075a}", run: () => Qt.callLater(() => Island.open("media", Island.screen, "key")), keep: true },
        { name: "T3 Code", need: "t3", sub: "Open T3 Code", glyph: "\u{f0a1e}", run: () => T3Code.focus() },
        { name: "Bluetooth", sub: "Pair and manage devices", glyph: "\u{f00af}", run: () => Notifs.openControls("bluetooth", "key") },
        { name: "Cleanup", sub: "Unused skills, caches, and idle projects", glyph: "\u{f00e2}", run: () => Qt.callLater(() => Island.open("cleanup", Island.screen, "key")), keep: true },
        { name: "Install software", sub: "Search Arch, the AUR and Flatpak · or type + name", also: "package app store pacman aur flatpak add remove uninstall", glyph: "\u{f03d7}", run: () => launcher.enterMode("+ "), keep: true },
        { name: "Software Update", sub: "Review and install updates", glyph: "\u{f06b0}", run: () => Qt.callLater(() => Island.open("updates", Island.screen, "key")), keep: true },
        { name: "Update in a terminal", sub: "Arch, the AUR and Flatpak", glyph: "\u{f018d}", run: () => Updates.terminal() },
        { name: "Do Not Disturb", sub: Notifs.dnd ? "On · turn off" : "Off · turn on", glyph: "\u{f0594}", run: () => { Notifs.toggleUserDnd(); } },
        { name: "Sound", sub: "Outputs, inputs, and microphone", glyph: "\u{f057e}", run: () => Notifs.toggleCenter("sound", "key") },
        { name: "Focus mode", sub: "Opaque windows, glass shell only", also: "desktop mode", glyph: "\u{f0f49}", run: () => Apps.run([Paths.bin + "/kuwai", "mode", "focus"]) },
        { name: "Default mode", sub: "Theme default translucency", also: "desktop mode", glyph: "\u{f0f49}", run: () => Apps.run([Paths.bin + "/kuwai", "mode", "default"]) },
        { name: "Glass mode", sub: "Liquid glass windows", also: "desktop mode", glyph: "\u{f0f49}", run: () => Apps.run([Paths.bin + "/kuwai", "mode", "glass"]) },
        { name: "Gaming mode", sub: "No blur or effects", also: "desktop mode", glyph: "\u{f0eb5}", run: () => Apps.run([Paths.bin + "/kuwai", "mode", "gaming"]) },
        { name: "Battery mode", sub: "Light effects for battery", also: "desktop mode", glyph: "\u{f0079}", run: () => Apps.run([Paths.bin + "/kuwai", "mode", "battery"]) },
        { name: "Controls", sub: "Wi-Fi, Bluetooth, DND, brightness, sound · Super+Ctrl+Space", glyph: "\u{f0493}", run: () => Notifs.toggleCenter("controls", "key") },
        { name: "Wi-Fi", sub: "Networks and connections · Super+Ctrl+Alt+W", glyph: "\u{f05a9}", run: () => Notifs.openControls("wifi") },
        { name: "Dim screen", sub: Settings.screenDim ? "On · turn off" : "Off · softer than the dimmest backlight", also: "flashbang night gamma dark dimmer", mark: "moon", run: () => Display.toggleDim() },
        { name: "Display", sub: "Brightness and night light", also: "brightness screen monitor night", mark: "sun", run: () => Notifs.openControls("", "key") },
        // vicinae's names for them (it went on 11-05), so the habit still works.
        { name: "Kill process", was: "Kill Process", power: "proc", sub: "End a process · or type kill zen", glyph: "\u{f0675}", run: () => launcher.enterMode("! "), keep: true },
        { name: "Kill port", was: "Kill Port", power: "port", sub: "Free a port · or type kill 3000", glyph: "\u{f0675}", run: () => launcher.enterMode("! :"), keep: true },
        { name: "Calculator", power: "calc", sub: "Math, units, currencies · or type =", also: "calc math calculate convert units currency", glyph: "=", run: () => launcher.enterMode("= "), keep: true },
        { name: "Emoji & symbols", power: "emoji", sub: "Emoji, symbols and glyphs · or type :", also: "emoji emoticon smiley symbols unicode picker", glyph: "\u{f0785}", run: () => launcher.enterMode(":"), keep: true },
        { name: "Nerd Font glyphs", power: "glyph", sub: "Glyphs for terminals and bars · or type ;", also: "glyph glyphs nerd font icons", glyph: "\u{f0f3c}", run: () => launcher.enterMode(";"), keep: true },
        { name: "Shazam", power: "shazam", brand: "shazam", sub: "Identify song playing", also: "shazam song identify music track what's playing recognize", run: () => Activities.shazamToggle() },
        { name: "Shazam history", power: "shazam-history", brand: "shazam", sub: "Songs you've identified", also: "shazam history songs identified", run: () => Qt.callLater(() => Activities.shazamOpen(Island.screen)), keep: true }
    ]

    // ── Conversions: "5 km to mi", "72 f in c", "100 usd to inr" ────────
    // ── The calculator (services/calc.js): math, "100 + 10%", units, mixed
    // units, currencies by code, name or sign. Units are offline; currencies
    // use open.er-api.com's daily rates (no key, nothing about you is sent),
    // cached 12 h in ~/.cache/kuwai/fx.json. With qalc installed (libqalculate,
    // what rofi-calc uses), anything else that looks like math goes to it.
    readonly property string fxPath: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/kuwai/fx.json"
    property var fx: null                 // { base: "USD", time, rates: { INR: 83.1, … } }
    FileView {
        id: fxFile
        path: launcher.fxPath
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { try { const d = JSON.parse(text()); if (d && d.rates) launcher.fx = { time: (d.time_last_update_unix || 0) * 1000, rates: d.rates }; } catch (e) {} }
    }
    Process {
        id: fxFetch
        command: ["sh", "-c", "mkdir -p \"$(dirname \"$1\")\" && curl -sf --max-time 6 --max-filesize 512K --proto =https https://open.er-api.com/v6/latest/USD -o \"$1.tmp\" && mv -f \"$1.tmp\" \"$1\"", "sh", launcher.fxPath]
    }
    readonly property var calcHit: {
        const h = Calc.evaluate(calcQuery, fx);
        if (h && (h.pending || h.rates) && (!fx || Date.now() - fx.time > 12 * 3600 * 1000) && !fxFetch.running)
            Qt.callLater(() => { fxFetch.running = true; });
        return h;
    }
    readonly property bool hasQalc: Island.launcherHasQalc
    property string qalcFor: ""
    property string qalcOut: ""
    readonly property string mode: Modes.modeOf(query)
    readonly property bool calcMode: mode === "calc"
    readonly property string calcQuery: calcMode ? CalcTape.resolve(query, Island.calcTape) : query
    Timer { id: qalcSoon; interval: 140; onTriggered: { qalc.running = false; launcher.qalcFor = launcher.query; qalc.running = true; } }
    Process {
        id: qalc
        // The text is an argument ("$1"), never part of the command.
        command: ["sh", "-c", "timeout 1.5 qalc -t -- \"$1\" 2>/dev/null", "sh", launcher.calcQuery.trim().replace(/^=\s*/, "")]
        stdout: StdioCollector {
            onStreamFinished: {
                launcher.qalcOut = Calc.qalcAnswer(launcher.qalcFor, text);
            }
        }
    }
    readonly property var calcRow: calcHit && !calcHit.pending
        ? { kind: "calc", card: true, name: calcHit.value, sub: calcHit.expr + " =", note: calcHit.note || "" }
        : calcHit && calcHit.pending ? { kind: "calc", card: true, name: "…", sub: calcHit.expr + " =", note: calcHit.note }
        : qalcOut && qalcFor === query ? { kind: "calc", card: true, name: qalcOut, sub: calcQuery.trim().replace(/^=\s*/, "") + " =", note: "" }
        : null
    readonly property var modes: Modes.PICKER.map(id => ({ name: Modes.MODES[id].title, sub: Modes.MODES[id].sub, prefix: Modes.MODES[id].prefix, glyph: Modes.MODES[id].glyph }))

    // ── `!`: processes and ports (bin/kuwai-procs) ──
    // Empty: yours, in the order you'd end them, then a few of the system's. A
    // name: what matches. A number (3000, :5173): what listens there. ↵ ends one
    // of yours (SIGTERM); a whole app or a service of yours is held (Theme.holdMs);
    // ⌃↵ forces (SIGKILL), always held. Another user's or the session's: not offered.
    // Also in words, as vicinae had them: "kill zen", "pkill node", "force
    // quit zen", "kill port 3000", "kill 3000", "port 3000", "free port 3000".
    // ("port" only before a number: "port forwarding" stays a search.)
    readonly property bool pkgMode: mode === "pkg"
    readonly property string pkgQuery: pkgMode ? Modes.bodyOf(query) : ""
    property var pkgHits: []
    property var pkgBy: ({})
    property bool pkgLoaded: false
    property bool pkgDone: true
    property bool pkgFresh: false
    property string pkgNote: ""
    onPkgQueryChanged: { pkgNote = ""; pkgLoaded = false; if (pkgMode) pkgSoon.restart(); }
    Timer {
        id: pkgSoon; interval: 350
        onTriggered: {
            if (launcher.pkgQuery.trim().length < 2) { launcher.pkgHits = []; return; }
            pkgSearch.running = false;
            launcher.pkgFresh = true;
            launcher.pkgDone = false;
            pkgSearch.running = true;
        }
    }
    function mergePkgs(by) {
        const repo = by.repo || [];
        const names = {};
        for (const p of repo) names[p.name] = true;
        return repo.concat((by.aur || []).filter(p => !names[p.name])).concat(by.flatpak || []);
    }
    function takePkgLine(line) {
        let ev = null;
        try { ev = JSON.parse(line); } catch (e) { return; }
        if (ev && ev.done) { pkgDone = true; pkgLoaded = true; return; }
        if (!ev || !ev.source || !Array.isArray(ev.rows)) return;
        const by = pkgFresh ? {} : Object.assign({}, pkgBy);
        pkgFresh = false;
        by[ev.source] = ev.rows;
        pkgBy = by;
        pkgHits = mergePkgs(by);
        pkgLoaded = true;
    }
    Process {
        id: pkgSearch
        command: [Paths.bin + "/kuwai-pkgs", "search", "--stream", launcher.pkgQuery.trim()]
        stdout: SplitParser { onRead: line => launcher.takePkgLine(line) }
        onExited: {
            launcher.pkgDone = true;
            if (launcher.pkgFresh && !launcher.pkgHits.length) launcher.pkgNote = "Couldn't search packages";
            launcher.pkgFresh = false;
            launcher.pkgLoaded = true;
        }
    }
    function runPkg(r, held) {
        const p = r.pkg;
        if (p.aur && !p.installed) { Updates.requestInstall(p.name); return; }
        if (Modes.commitOf(r) === "hold" && !held) return;
        const done = p.flatpak ? Updates.change(p.installed ? "flatpak-remove" : "flatpak-add", p.installed ? p.id : p.repo + ":" + p.id)
                               : Updates.change(p.installed ? "remove" : "add", p.name);
        if (!done)
            pkgNote = Updates.running ? "An update is running: " + (p.installed ? "remove " : "install ") + p.name + " when it's done" : "Not enough free space to install " + p.name;
    }
    function pkgRow(p) {
        const where = p.flatpak ? "Flatpak · " + p.repo : p.aur ? (p.installed ? "AUR" : "AUR · ↵ reads its build files first") : p.repo;
        const weight = p.size ? " · " + Sizes.bytes(p.size) : p.aur && p.votes !== undefined ? " · " + p.votes + (p.votes === 1 ? " vote" : " votes") : "";
        return { kind: "pkg", pkg: p, name: p.name,
                 sub: where + (p.version ? " · " + p.version : "") + weight + (p.installed ? " · installed" : "") + (p.desc ? " · " + p.desc : ""),
                 glyph: p.installed ? "\u{f012c}" : "\u{f03d7}" };
    }
    readonly property var providers: Island.launcherProviders
    readonly property var extProvider: {
        const m = query.match(/^(\w+)\s+\S/);
        return m ? providers.find(p => p.prefix === m[1]) || null : null;
    }
    readonly property string extQuery: extProvider ? query.replace(/^\w+\s+/, "") : ""
    property var extHits: []
    property bool extLoaded: false
    property bool extPinned: false
    onExtQueryChanged: { if (extPinned) return; extLoaded = false; if (extProvider) extSoon.restart(); }
    Timer {
        id: extSoon
        interval: 250
        onTriggered: {
            if (!launcher.extProvider) return;
            extRun.running = false;
            extRun.command = [Paths.bin + "/kuwai-ext", "query", launcher.extProvider.name, launcher.extQuery];
            extRun.running = true;
        }
    }
    Process {
        id: extRun
        stdout: StdioCollector {
            onStreamFinished: {
                try { launcher.extHits = JSON.parse(text) || []; } catch (e) { launcher.extHits = []; }
                launcher.extLoaded = true;
            }
        }
    }
    readonly property bool procMode: mode === "proc"
    readonly property bool shellMode: mode === "shell"
    readonly property string shellQuery: shellMode ? Modes.bodyOf(query).trim() : ""
    readonly property var webHit: mode === "search" ? WebSearch.webSearchFor(query, Settings.searchEngine) : null
    readonly property bool webBang: !!webHit && webHit.bang !== ""
    readonly property int powerLead: 1200
    property string pickerChoice: ""
    readonly property bool pickerMode: mode === "emoji" || mode === "glyph"
    readonly property string pickTab: Modes.pickerTabOf(query, pickerChoice)
    readonly property int tabsH: pickerMode ? Theme.sp(48) : 0
    function pickTabTo(id) {
        if (!pickerMode || id === pickTab) return;
        pickerChoice = id;
        const text = Modes.switchPicker(query, id);
        const at = field.cursorPosition - (field.text.length - text.length);
        field.text = text;
        field.cursorPosition = Math.max(1, Math.min(text.length, at));
    }
    onPickerModeChanged: if (!pickerMode) pickerChoice = ""
    readonly property string procQuery: procMode ? Modes.bodyOf(query) : ""
    function enterMode(prefix) { field.text = prefix; field.cursorPosition = prefix.length; field.forceActiveFocus(); }
    property int tapeSel: -1
    property bool recalling: false
    function calcExpr(r) { return String(r.sub || "").replace(/\s*=\s*$/, ""); }
    function copyCalc(value) {
        Quickshell.execDetached(["wl-copy", "--", String(value).replace(/,(?=\d{3})/g, "")]);
        Moments.show({ kind: "copied", glyph: "copy", label: "Copied", value: String(value), ring: -1, tone: Theme.textPrimary }, Theme.copiedMs);
    }
    function pinCalc(r) {
        if (!r || r.kind !== "calc" || r.name === "…") return;
        Island.pinCalc(calcExpr(r), r.name);
        Island.close();
    }
    function recall(d) {
        const tape = Island.calcTape;
        if (!tape.length) return;
        const i = Math.max(-1, Math.min(tape.length - 1, tapeSel + d));
        recalling = true;
        field.text = i < 0 ? "= " : "= " + tape[i].expr;
        field.cursorPosition = field.text.length;
        recalling = false;
        tapeSel = i;
    }
    function calcKeys(event) {
        const k = event.key, ctrl = event.modifiers & Qt.ControlModifier;
        const r = results[current];
        if (ctrl && (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_P)) { if (!event.isAutoRepeat) pinCalc(r); return true; }
        if ((k === Qt.Key_Up || k === Qt.Key_Down) && !ctrl && Island.calcTape.length) { recall(k === Qt.Key_Up ? 1 : -1); return true; }
        return false;
    }
    property var procHits: []
    property bool procLoaded: false
    property bool procStaged: false
    property bool holdForce: false
    property int endedPid: 0
    property Item holdPill: null
    readonly property bool holding: !!holdPill && holdPill.holding
    property string procNote: ""
    onProcQueryChanged: if (!procStaged) { procNote = ""; procLoaded = false; if (procMode) procSoon.restart(); }
    onProcModeChanged: if (procMode && !procStaged) { procLoaded = false; procSoon.restart(); }
    Timer { id: procSoon; interval: 180; onTriggered: procs.refresh() }
    Timer { interval: 2500; repeat: true; running: launcher.showing && launcher.procMode && !launcher.procStaged && !launcher.holding && !procEnd.running; onTriggered: procs.refresh() }
    Process {
        id: procs
        property string requested: ""
        function refresh() {
            if (!launcher.showing || !launcher.procMode || launcher.procStaged || launcher.holding) return;
            if (running) { procSoon.restart(); return; }
            requested = launcher.procQuery;
            command = [Paths.bin + "/kuwai-procs", requested];
            running = true;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                if (launcher.procStaged || !launcher.showing || !launcher.procMode || launcher.holding || procs.requested !== launcher.procQuery) return;
                try { launcher.procHits = JSON.parse(text) || []; } catch (e) { launcher.procHits = []; }
                launcher.procLoaded = true;
            }
        }
    }
    Process {
        id: procEnd
        property string who: ""
        stdout: StdioCollector {
            onStreamFinished: {
                let r = {};
                try { r = JSON.parse(text); } catch (e) {}
                const why = String(r.why || "");
                launcher.procNote = r.ok && r.gone !== false ? "Ended " + procEnd.who
                    : r.ok ? procEnd.who + " is still running · hold Ctrl+↵ to force"
                    : "Couldn't end " + procEnd.who + (/session/.test(why) ? " · your session needs it" : /not yours/.test(why) ? " · it isn't yours"
                        : /another one|already/.test(why) ? " · it already ended" : /launcher/.test(why) ? " · it runs this launcher" : "");
                procSoon.restart();
            }
        }
    }
    // A file's other two answers (⌃↵, ⌥↵; and its row's menu).
    // What ↵ does to a result, as its row and its menu say it.
    readonly property var verbs: Modes.VERBS
    property int menuAt: -1                       // a row whose menu is open (the rehearsal stages it)
    function fileFolder(r) { Apps.open(r.dir ? r.path : r.path.slice(0, r.path.lastIndexOf("/"))); Island.close(); }
    function copyPath(r) { Quickshell.execDetached(["wl-copy", "--", r.path]); Island.close(); }
    function kuraFolder(r) { if (r.onDisk) Kura.reveal(r.hit); }
    function kuraCopy(r) { if (r.onDisk) Kura.copyPath(r.hit); else Kura.copyText(r.hit); Island.close(); }
    function endProc(r, force, held) {
        if (!r || r.kind !== "proc" || procEnd.running) return;
        const p = r.proc, how = ProcRows.endKind(p);
        if (how === "none") { procNote = r.name + (p.protected ? " · your session needs it" : p.pid ? " · it isn't yours" : " · its owner is hidden"); return; }
        if ((how === "hold" || force) && !held) return;
        procEnd.who = r.name;
        endedPid = p.pid;
        procEnd.command = [Paths.bin + "/kuwai-procs", "--end", String(p.pid)].concat(p.start ? ["--start", String(p.start)] : []).concat(force ? ["--force"] : []);
        procEnd.running = true;
    }
    property var iconMemo: ({})
    function procIcon(p) {
        const logo = ProcRows.logo(ProcRows.title(p)) || ProcRows.logo(p.exe || p.name);
        if (logo) return String(Qt.resolvedUrl("../../assets/" + logo));
        for (const k of ProcRows.iconKeys(p)) {
            if (!(k in iconMemo)) {
                const e = DesktopEntries.heuristicLookup(k);
                iconMemo[k] = e && e.icon && ProcRows.sameApp(AppMatch.entryKeys(e), k) ? e.icon : NotifAdapters.iconSource(k.toLowerCase()) ? k.toLowerCase() : "";
            }
            if (iconMemo[k]) return iconMemo[k];
        }
        return "";
    }
    function procRow(p) {
        return { kind: "proc", proc: p, name: ProcRows.title(p), sub: ProcRows.sub(p), icon: procIcon(p), mark: ProcRows.mark(p), end: ProcRows.endKind(p) };
    }

    // "timer 10m pizza", "25m", "1h30m tea": a timer row (services/Timers).
    readonly property var timerRow: {
        const m = /^(?:timer\s+)?(\d+(?:\.\d+)?\s*(?:h|hr|hours?|m|min|mins|minutes?|s|sec|secs|seconds?)(?:\s*\d+\s*(?:m|min|s|sec))?|\d+:\d{2})(?:\s+(.+))?$/i.exec(query.trim());
        if (!m) { const t = /^timer\s+(\d+)(?:\s+(.+))?$/i.exec(query.trim()); if (!t) return null; return { secs: +t[1] * 60, name: t[2] || "" }; }
        const secs = Timers.parse(m[1]);
        return secs > 0 ? { secs: secs, name: m[2] || "" } : null;
    }

    // "remind me at 5 to call mum", "in 20m stretch", "tomorrow 9am dentist" (services/Reminders).
    readonly property var remindRow: /^(remind\b|in\s+\d|tomorrow\s+\d)/i.test(query.trim()) ? Reminders.parse(query) : null
    // "alarm 7:30", "alarm 6am gym" (services/Alarms).
    readonly property var alarmRow: /^alarm\s+\d/i.test(query.trim()) ? Alarms.parse(query) : null
    // "note buy milk": a line in ~/Notes/inbox.md (services/Notes).
    readonly property string noteText: { const m = /^note\s+(.+)$/i.exec(query.trim()); return m ? m[1] : ""; }
    // "pomodoro" / "pomo": 25 min work, 5 min break, ×4, then 15 (services/Timers).
    readonly property bool pomoRow: /^(pomodoro|pomo)$/i.test(query.trim())

    // A plain arithmetic expression (digits, + - * / % ^ ( ) .) and its value.
    readonly property var calc: {
        const q = query.trim().replace(/×/g, "*").replace(/÷/g, "/").replace(/,/g, ".");
        if (!/^[\d\s+\-*/().%^]+$/.test(q) || !/\d/.test(q) || !/[+\-*/%^]/.test(q)) return null;
        try {
            const v = Function('"use strict"; return (' + q.replace(/\^/g, "**") + ");")();
            if (typeof v !== "number" || !isFinite(v)) return null;
            return { expr: q, value: Math.round(v * 1e10) / 1e10 };
        } catch (e) { return null; }
    }

    // How well `needle` matches: the name fuzzily (letters in order, word
    // starts count most); the other fields (generic name, keywords) only as
    // a whole word start, so "fire" finds Firefox, not every app whose
    // description has an f, an i, an r and an e somewhere.
    function score(needle, name, others) {
        return AppMatch.scoreMatch(needle, name, others);
    }

    // One list, in sections: the best match first (Top Hit), then by kind.
    // Empty: what you open most, then kuwai's actions. Section headers are
    // rows the selection skips.
    readonly property var results: {
        const q = query.trim().toLowerCase();
        const out = [];
        const section = (title, rows) => { if (rows.length) out.push({ kind: "header", name: title }, ...rows); };
        if (extProvider) {
            const p = extProvider;
            if (!extLoaded) out.push({ kind: "tips", name: "", sub: "Asking " + p.title + "…", tips: [] });
            else section(p.title, extHits.map(h => ({ kind: "ext", name: h.title, sub: h.sub || (h.url ? h.url : ""), glyph: h.glyph || p.glyph || "\u{f0349}", ext: h })));
            return out;
        }
        // `=`: the calculator alone, with what to try when it's empty.
        if (calcMode) {
            if (calcRow) section("Calculator", [calcRow]);
            else out.push({ kind: "tips", name: "Try", tips: ["12 × 7", "100 + 10%", "10 km to miles", "20 usd to yen", "6 mi + 376 yd to m"],
                            sub: launcher.hasQalc ? "" : "Install libqalculate for anything else (sqrt, dates, any unit)" });
            return out;
        }
        // `>`: every mode and action by name (Settings, Themes… without the keys).
        if (mode === "modes") {
            const n = query.slice(1).trim().toLowerCase();
            if (choosingModel) {
                const needle = n.replace(/^models?\s*/, "");
                const models = agentModels.filter(m => Modes.commandMatch(needle, m.name, m.id));
                if (models.length) section("Start here · Devin", models);
                else out.push({ kind: "tips", name: "", sub: !have.devin ? "Install Devin CLI to choose a hosted model"
                    : !Island.agentCatalog ? "Checking available models…" : !agentModels.length ? "Check your Devin sign-in, then try again" : "No model matches", tips: [] });
                return out;
            }
            // `also`: an old name it still answers to ("vitals" → System).
            const hit = x => (!x.need || launcher.have[x.need]) && Modes.commandMatch(n, x.name, x.sub, x.also);
            section("Resume", tasks.filter(t => n ? hit(t) : t.priority));
            section("Modes", modes.filter(hit).map(m => ({ kind: "mode", name: m.name, sub: m.sub + "  ·  " + m.prefix.trim(), glyph: m.glyph, prefix: m.prefix })));
            section("Run", actions.filter(hit).map(a => ({ kind: "action", action: a, name: a.name, sub: a.sub, glyph: a.glyph, mark: a.mark, brand: a.brand })));
            section("Settings", Modes.settingsJumps(n).map(launcher.jumpRow));
            return out;
        }
        if (pkgMode) {
            const n = pkgQuery.trim();
            if (pkgNote) out.push({ kind: "tips", name: "", sub: pkgNote, tips: [] });
            if (n.length < 2) out.push({ kind: "tips", name: "", prefix: "+ ", sub: "Type a package name: Arch, the AUR and Flatpak", tips: ["+ firefox", "+ ripgrep", "+ obs"] });
            else if (!pkgLoaded) out.push({ kind: "tips", name: "", sub: "Searching…", tips: [] });
            else if (!pkgHits.length && pkgDone) return out;
            else {
                section("Arch", pkgHits.filter(p => !p.aur && !p.flatpak).map(pkgRow));
                section("AUR", pkgHits.filter(p => p.aur).map(pkgRow));
                section("Flatpak", pkgHits.filter(p => p.flatpak).map(pkgRow));
                if (!pkgDone) out.push({ kind: "tips", name: "", sub: "Searching…", tips: [] });
            }
            return out;
        }
        if (shellMode) {
            if (shellQuery) section("Shell", [{ kind: "shell", name: shellQuery, sub: "Run in terminal", cmd: shellQuery, glyph: "$" }]);
            else out.push({ kind: "tips", name: "", prefix: "$ ", sub: "Run a shell command in a terminal", tips: ["htop", "git status", "df -h"] });
            return out;
        }
        if (procMode) {
            const n = procQuery.trim();
            const port = /^:?\d{1,5}$/.test(n);
            if (procNote) out.push({ kind: "tips", name: "", sub: procNote, tips: [] });
            if (!procLoaded) out.push({ kind: "tips", name: "", sub: "Reading what's running…", tips: [] });
            else if (!procHits.length) out.push({ kind: "tips", name: "", prefix: "! ", sub: "", tips: ["! zen", "! 3000", "! node"] });
            else {
                const parts = ProcRows.split(procHits);
                section(port ? "Listening on " + n.replace(/^:/, "") : n ? "Yours" : "Using the most", parts.yours.map(launcher.procRow));
                section("System", parts.system.map(launcher.procRow));
            }
            return out;
        }
        // `:` emoji, `;` Nerd-font glyphs (HyDE's databases, services/Glyphs).
        if (pickerMode) {
            const tab = pickTab;
            const emo = tab === "emoji", sym = tab === "symbols";
            if (tab === "glyphs") Glyphs.wantGlyphs = true; else Glyphs.wantEmoji = true;
            const body = Modes.bodyOf(query);
            const picks = !body.trim() ? Glyphs.recentPicks().filter(p => Modes.tabOfPick(p) === tab) : [];
            const picked = new Set(picks.map(p => p.ch));
            if (!sym && (emo ? Glyphs.emojiMissing : Glyphs.glyphsMissing))
                out.push({ kind: "tips", name: "", sub: (emo ? "Emoji" : "Glyphs") + " list isn't installed yet", tips: [] });
            section("Recent", picks.map(launcher.pickRow));
            if (sym) {
                section("Symbols", Symbols.searchSymbols(body, 60).filter(x => !picked.has(x.ch)).map(launcher.symbolRow));
                return out;
            }
            const hits = Glyphs.search(emo ? Glyphs.emoji : Glyphs.glyphs, body, 60).filter(e => !picked.has(e.ch));
            const symbols = emo && body.trim() ? Symbols.searchSymbols(body, 8).map(launcher.symbolRow) : [];
            const codeFirst = Symbols.codepointQuery(body) !== null;
            if (codeFirst) section("Symbols", symbols);
            section(emo ? "Emoji" : "Glyphs", hits.map(e => ({ kind: emo ? "emoji" : "glyph", name: e.name, sub: emo ? "Emoji" : "Nerd Font glyph", ch: e.ch, glyph: e.ch })));
            if (!codeFirst) section("Symbols", symbols);
            return out;
        }
        if (kuraOnly) {
            if (fileRows.length) section(kuraAsk.text ? "Files" : "Recent", fileRows);
            else if (!kuraDown && !Kura.peekAnswered) out.push({ kind: "tips", name: "", sub: "Searching…", tips: [] });
            else if (!kuraAsk.text) out.push({ kind: "tips", name: "", sub: "Type a file, screenshot, meeting or dictation", tips: [] });
            return out;
        }
        if (!q) {
            section("Resume", tasks.filter(t => t.priority));
            // What you use most as one row of icons (a dock): icons are found
            // faster than names, and one row leaves the list for actions.
            // ←/→ walk it, ↩ opens, ⌥1…⌥8 open one directly. Fewer than
            // three used apps yet: plain rows.
            const top = apps.map(e => ({ e: e, f: frecency(e.id) })).filter(x => x.f > 0).sort((a, b) => b.f - a.f).slice(0, 8)
                            .map(x => ({ kind: "app", entry: x.e, name: x.e.name, sub: x.e.genericName || x.e.comment || "", icon: x.e.icon }));
            if (top.length >= 3) section("Frequent", [{ kind: "dock", name: "Frequent", items: top }]);
            else section("Frequent", top);
            const frequent = actions.filter(a => !a.need || launcher.have[a.need])
                .sort((a, b) => frecency(launcher.actionKey(b)) - frecency(launcher.actionKey(a))).slice(0, 3);
            section("Actions", [commandBrowser, ...frequent.map(a => ({ kind: "action", action: a, name: a.name, sub: a.sub, glyph: a.glyph, mark: a.mark, brand: a.brand }))]);
            // Every app, A to Z, to browse instead of search (scroll or ↓).
            section("All applications", apps.slice().sort((a, b) => a.name.localeCompare(b.name))
                                            .map(e => ({ kind: "app", entry: e, name: e.name, sub: e.genericName || e.comment || "", icon: e.icon })));
            return out;
        }
        if (webBang && webHit) {
            section("Web", [{ kind: "web", name: webHit.title, sub: webHit.label + "  ·  " + webHit.bang, url: webHit.url, glyph: "\u{f059f}" }]);
            return out;
        }
        const appsHit = [], winHit = [], actHit = [];
        if (/^(?:commands?|command palette|browse commands|actions|modes)$/.test(q))
            actHit.push(Object.assign({}, commandBrowser, { rank: launcher.powerLead, lead: launcher.powerLead }));
        const resume = /^(?:return|resume|next|away|attention)$/.test(q);
        if (resume) section("Resume", tasks.filter(t => t.priority));
        for (const e of apps) {
            const m = score(q, e.name, [e.genericName, (e.keywords || []).join(" "), e.id]);
            if (m) appsHit.push({ kind: "app", entry: e, name: e.name, pos: m.pos, sub: e.genericName || e.comment || "", icon: e.icon, rank: AppMatch.blendFrecency(m.score, frecency(e.id), 75) });
        }
        for (const t of Hyprland.toplevels.values) {
            const cls = t.lastIpcObject ? (t.lastIpcObject.class || "") : "";
            const app = cls ? DesktopEntries.heuristicLookup(cls) : null;
            const context = workspaceContext(t.workspace);
            const m = /^workspace \d+$/.test(q)
                ? (t.workspace && "workspace " + Windows.workspaceLabel(t.workspace.id) === q ? { score: launcher.powerLead, pos: [] } : null)
                : score(q, t.title, [cls, app ? app.name : "", context]);
            if (m) winHit.push({ kind: "window", toplevel: t, name: t.title || cls, pos: m.pos, sub: [app ? app.name : cls, context].filter(Boolean).join(" · "), icon: app ? app.icon : cls.toLowerCase(), rank: m.score * 0.85 });
        }
        const power = Modes.powerHits(q);
        for (const a of actions) {
            if (a.need && !launcher.have[a.need]) continue;
            const m = score(q, a.name, [a.sub, a.also || ""]);
            const lead = a.power && power.indexOf(a.power) >= 0 ? launcher.powerLead - power.indexOf(a.power) : 0;
            if (m || lead) actHit.push({ kind: "action", action: a, name: a.name, pos: m ? m.pos : [], sub: a.sub, glyph: a.glyph, mark: a.mark, brand: a.brand, lead: lead, rank: (m ? AppMatch.blendFrecency(m.score * 0.9, frecency(launcher.actionKey(a)), 35) : 0) + lead });
        }
        // Weak matches go when a strong one exists (fuzzy noise).
        const all = [...appsHit, ...winHit, ...actHit];
        const bestRank = all.reduce((b, r) => Math.max(b, r.rank - (r.lead || 0)), 0);
        const keep = r => r.lead > 0 || r.rank - (r.lead || 0) >= bestRank * 0.35;
        const by = rows => rows.filter(keep).sort((a, b) => b.rank - a.rank);
        if (calcRow) section("Calculator", [calcRow]);
        if (timerRow) section("Timer", [{ kind: "timer", name: "Start a " + Timers.label(timerRow.secs) + " timer" + (timerRow.name ? " · " + timerRow.name : ""), sub: "In the island, with a ring", glyph: "\u{f13ab}", secs: timerRow.secs, label: timerRow.name }]);
        if (remindRow) section("Reminder", [{ kind: "remind", name: "Remind me " + Reminders.when(remindRow.at) + " · " + remindRow.text, sub: "In the island and as a notification", glyph: "\u{f009a}" }]);
        if (alarmRow) section("Alarm", [{ kind: "alarm", name: "Alarm " + (Dates.dayOffset(alarmRow.at) === 0 ? Dates.time(alarmRow.at) : Dates.weekdayTime(alarmRow.at)) + (alarmRow.label !== "Alarm" ? " · " + alarmRow.label : ""), sub: Alarms.canWake ? "Wakes the laptop if it's asleep" : "Rings when the laptop is awake (Settings → Reminders & Alarms to wake it)", glyph: "\u{f0020}" }]);
        if (noteText) section("Note", [{ kind: "note", name: "Note “" + noteText + "”", sub: "Added to " + Notes.file.replace(Quickshell.env("HOME"), "~"), glyph: "\u{f0219}", text: noteText }]);
        if (pomoRow) section("Focus", [{ kind: "pomo", name: Timers.pomo ? "Stop the pomodoro" : "Start a pomodoro", sub: "25 min work · 5 min break · ×4, then 15", glyph: "\u{f13ab}" }]);
        const top = topHit(q, all);
        if (top) section("Top hit", [top]);
        if (!resume && q.length >= 2) section("Tasks", tasks.filter(t => Modes.commandMatch(q, t.name, t.sub, t.also)).slice(0, 4));
        section("Applications", by(appsHit).filter(r => r !== top).slice(0, 8));
        section("Windows", by(winHit).filter(r => r !== top).slice(0, 5));
        section("Actions", by(actHit).filter(r => r !== top).slice(0, 4));
        section("Files", fileRows);
        // Settings pages that match ("idle", "screensaver", "24-hour"), like Spotlight.
        if (q.length >= 3) {
            const jumps = Modes.settingsJumps(q).map(launcher.jumpRow);
            const pages = SettingsIndex.search(q).filter(x => !jumps.some(j => j.page === x.id)).map(x => ({ kind: "setting", name: x.label, sub: "Settings", glyph: x.glyph, page: x.id }));
            section("Settings", jumps.concat(pages).slice(0, 3));
        }
        // Last: the web, for anything the machine doesn't have.
        if (!calcRow && !timerRow && !remindRow && !alarmRow && !noteText && !pomoRow && !appsHit.length && /^[\w.+-]{2,}$/.test(query.trim())) section("Install", [{ kind: "findpkg", name: "Find “" + query.trim() + "” to install", sub: "Arch, AUR and Flatpak", glyph: "\u{f03d7}" }]);
        if (!calcRow && !timerRow && !remindRow && !alarmRow && !noteText && !pomoRow && webHit) section("Web", [{ kind: "web", name: webHit.title, sub: webHit.label, url: webHit.url, glyph: "\u{f059f}" }]);
        return out;
    }
    function topHit(q, rows) {
        let top = null, exact = false;
        for (const row of rows) {
            const match = (row.kind === "app" || row.kind === "action") && row.name.toLowerCase() === q;
            if (!top || (match !== exact ? match : row.rank > top.rank)) {
                top = row;
                exact = match;
            }
        }
        return top;
    }
    readonly property var commandBrowser: ({ kind: "mode", name: "Browse commands", sub: "Type > for actions and settings", glyph: ">", prefix: ">" })
    function jumpRow(j) { return { kind: "setting", name: j.name, sub: j.sub, glyph: j.glyph, page: j.page }; }
    function symbolRow(sym) { return { kind: "symbol", name: sym.name, sub: sym.code, ch: sym.ch, glyph: sym.ch }; }
    function pickRow(p) {
        const tab = Modes.tabOfPick(p);
        if (tab === "glyphs") { const g = Glyphs.glyphs.find(x => x.ch === p.ch); return { kind: "glyph", name: g ? g.name : p.code, sub: "Nerd Font glyph", ch: p.ch, glyph: p.ch }; }
        return { kind: p.symbol ? "symbol" : "emoji", name: p.name, sub: p.symbol ? p.code : "Emoji", ch: p.ch, glyph: p.ch };
    }
    function isRow(r) { return !!r && r.kind !== "header" && r.kind !== "tips"; }
    // The dock row's chosen tile (←/→ while the dock row is selected).
    property int dockSel: 0
    readonly property var dockRow: results.find(r => r.kind === "dock") || null
    readonly property bool onDock: !!results[current] && results[current].kind === "dock"
    onDockRowChanged: dockSel = 0
    readonly property int selectable: results.filter(r => launcher.isRow(r)).length
    readonly property var tipsRow: results.find(r => r.kind === "tips" && r.tips && r.tips.length > 0) || null
    property int tipSel: -1
    onTipsRowChanged: tipSel = -1
    function tipText(t) { return (tipsRow && tipsRow.prefix !== undefined ? tipsRow.prefix : "= ") + t.replace(/^! /, "").replace("×", "*"); }
    function tryTip(t) { field.text = tipText(t); field.cursorPosition = field.text.length; field.forceActiveFocus(); }
    readonly property string currentName: {
        const r = results[current];
        if (!selectable && tipsRow && tipSel >= 0) return "Try " + tipsRow.tips[tipSel];
        if (!r || !isRow(r)) return "";
        if (r.kind === "dock") { const it = r.items[Math.max(0, Math.min(dockSel, r.items.length - 1))]; return it ? it.name || "" : ""; }
        return (r.name || "") + (r.sub ? ", " + r.sub : "");
    }
    readonly property string emptyNote: {
        if (procMode && procLoaded && !procHits.length) {
            const n = procQuery.trim();
            return /^:?\d{1,5}$/.test(n) ? "Nothing listens on " + n.replace(/^:/, "") : n ? "Nothing running matches “" + n + "”" : "Nothing running";
        }
        if (pkgMode && pkgLoaded && pkgDone && !pkgHits.length && pkgQuery.trim().length >= 2) return "No package matches “" + pkgQuery.trim() + "”";
        return "";
    }
    // New results snap: the selection lands on the first real row and the list
    // is back at the top on the same frame. No highlight travels between
    // keystrokes (DESIGN.md: searching snaps, no choreography between keys) —
    // each row draws its own selection, like Spotlight.
    property string chosen: ""
    property string chosenQuery: ""
    function identity(r) {
        if (!r || !isRow(r)) return "";
        return r.kind + ":" + (r.entry?.id || r.hit?.id || r.toplevel?.address || r.path || r.key || r.name);
    }
    function remember() {
        chosen = identity(results[current]);
        chosenQuery = query;
    }
    function reveal() { if (current >= 0) list.positionViewAtIndex(current, ListView.Contain); }
    onResultsChanged: {
        // Processes refresh under you: the selection stays on the same process
        // (by pid), never slides to another one you might then end.
        if (procMode && selPid) {
            const at = results.findIndex(r => r.kind === "proc" && r.proc.pid === selPid);
            if (at >= 0) { current = at; Qt.callLater(reveal); return; }
            if (selPid === endedPid) { current = -1; endedPid = 0; return; }
        }
        if (chosen && query === chosenQuery && mode === "search") {
            const at = results.findIndex(r => identity(r) === chosen);
            if (at >= 0) { current = at; Qt.callLater(reveal); return; }
        }
        chosen = "";
        current = results.findIndex(r => launcher.isRow(r));
        selPid = procMode && results[current]?.proc ? results[current].proc.pid : 0;
        list.positionViewAtBeginning();
    }
    property int selPid: 0
    onCurrentChanged: {
        holdForce = false;
        const r = results[current];
        selPid = procMode && r && r.kind === "proc" ? r.proc.pid : 0;
    }

    function arrive() {
        tasks = taskRows(Agents.items, Agents.next, Agents.head.done);
        if (Island.prefill) { field.text = Island.prefill; field.cursorPosition = field.text.length; Island.prefill = ""; }
        else field.text = "";
    }
    function reopened() {
        chosen = "";
        arrive();
        current = results.findIndex(r => launcher.isRow(r));
        list.positionViewAtBeginning();
        field.forceActiveFocus();
        refocusSoon.restart();
    }
    Timer { id: refocusSoon; interval: 0; onTriggered: if (Island.panel === "launcher" && !field.activeFocus) field.forceActiveFocus() }

    function run(r) {
        if (!r) return;
        if (r.kind === "agentModel") { agentHere("devin", r.id); return; }
        if (r.kind === "task") { returnToTask(r.key); return; }
        if (r.kind === "ext") {
            if (r.ext.url) { if (Links.safeLink(r.ext.url)) Apps.open(r.ext.url); }
            else if (r.ext.run) Apps.run(r.ext.run);
            Island.close();
            return;
        }
        if (r.kind === "proc") { endProc(r, false); return; }
        if (r.kind === "pkg") { runPkg(r, false); return; }
        if (r.kind === "emoji" || r.kind === "glyph" || r.kind === "symbol") {
            // Typed into the window you came from once the island lets go of
            // the keyboard, and left on the clipboard too.
            Glyphs.used(r.ch);
            Quickshell.execDetached(["sh", "-c", "sleep 0.18; exec \"$1\" paste-text \"$2\"", "sh", Paths.bin + "/kuwai-clip", r.ch]);
        } else if (r.kind === "mode") {
            enterMode(r.prefix);
            return;
        } else if (r.kind === "calc") {
            if (r.name === "…") return;
            Quickshell.execDetached(["wl-copy", "--", r.name.replace(/,(?=\d{3})/g, "")]);
            Island.tapePush(calcExpr(r), r.name);
        } else if (r.kind === "dock") {
            run(r.items[Math.max(0, Math.min(dockSel, r.items.length - 1))]);
            return;
        } else if (r.kind === "app") {
            used(r.entry.id);
            Apps.launch(r.entry);
        } else if (r.kind === "timer") {
            Timers.start(r.secs, r.label);
        } else if (r.kind === "remind") {
            Reminders.add(query);
        } else if (r.kind === "setting") {
            Qt.callLater(() => Island.openSettings(r.page));
            return;
        } else if (r.kind === "alarm") {
            Alarms.add(query);
        } else if (r.kind === "note") {
            Notes.add(r.text);
        } else if (r.kind === "pomo") {
            Timers.pomo ? Timers.stopPomo() : Timers.startPomo();
        } else if (r.kind === "file") {
            Apps.open(r.path);
        } else if (r.kind === "kura") {
            if (!r.onDisk) { Kura.openInPanel(fileAsk, r.hit); return; }
            Kura.noteOpened(r.hit.path);
            Apps.open(r.hit.path);
        } else if (r.kind === "kuraAll") {
            Kura.openInPanel(r.query || fileAsk, null);
            return;
        } else if (r.kind === "shell") {
            const cmd = String(r.cmd || "").trim();
            if (cmd) Apps.run([Paths.bin + "/kuwai-term", "--title", cmd.slice(0, 48), "--", "sh", "-c", 'eval "$1"; printf "\\n[Press Enter to close]"; read -r _', "sh", cmd]);
        } else if (r.kind === "findpkg") {
            enterMode("+ " + query.trim());
            return;
        } else if (r.kind === "web") {
            if (r.url && Links.safeLink(r.url)) Apps.open(r.url);
        } else if (r.kind === "window") {
            const addr = String(r.toplevel && r.toplevel.address || "").replace(/^0x/i, "");
            if (/^[0-9a-fA-F]+$/.test(addr)) Hyprland.dispatch("hl.dsp.focus({window = 'address:0x" + addr + "'})");
        } else if (r.kind === "action") {
            used(launcher.actionKey(r.action));
            if (!r.action.keep) Island.close();
            r.action.run();
            return;
        }
        Island.close();
    }
    function marked(name, pos) {
        const esc = c => c === "<" ? "&lt;" : c === ">" ? "&gt;" : c === "&" ? "&amp;" : c;
        const hit = new Set(pos);
        let out = "";
        for (let i = 0; i < name.length; i++)
            out += hit.has(i) ? "<font color=\"" + Theme.accentText + "\">" + esc(name[i]) + "</font>" : esc(name[i]);
        return out;
    }
    function page(d) {
        if (!selectable) return;
        let i = current, left = launcher.maxRows;
        for (let j = current + d; j >= 0 && j < results.length && left > 0; j += d) if (isRow(results[j])) { i = j; left--; }
        current = i;
        remember();
        list.positionViewAtIndex(current, ListView.Contain);
        if (current <= 1) list.positionViewAtBeginning();
    }
    function move(d) {
        if (!selectable) {
            if (tipsRow) { const n = tipsRow.tips.length; tipSel = tipSel < 0 ? (d > 0 ? 0 : n - 1) : (tipSel + d + n) % n; }
            return;
        }
        let i = current;
        do { i = (i + d + results.length) % results.length; } while (!isRow(results[i]));
        current = i;
        remember();
        list.positionViewAtIndex(current, ListView.Contain);
        if (current <= 1) list.positionViewAtBeginning();
    }

    // ── Search ───────────────────────────────────────────────────────────
    Item {
        id: search
        x: 20; y: 12                    // the panel's one gutter (its footer's)
        width: parent.width - 40
        height: 40
        Icon {
            id: lens
            anchors.verticalCenter: parent.verticalCenter
            name: "magnifying-glass"
            size: Theme.glyphM
            color: field.activeFocus && field.text !== "" ? Theme.accentText : Theme.textTertiary
            Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.colorMs } }
        }
        TextInput {
            id: field
            anchors { left: lens.right; leftMargin: 12; right: parent.right; verticalCenter: parent.verticalCenter }
            focus: true
            font.family: Theme.fontText
            font.pixelSize: Theme.tTitle3
            font.variableAxes: ({ "opsz": Theme.opszFor(Theme.tTitle3), "wght": Theme.wRegular })
            color: Theme.textPrimary
            selectionColor: Qt.alpha(Theme.accent, 0.45)
            selectedTextColor: Theme.textPrimary
            cursorDelegate: SpringCaret { color: Theme.accent }
            Accessible.role: Accessible.EditableText
            Accessible.name: "Search apps, windows, actions"
            Accessible.description: launcher.currentName
            onTextChanged: launcher.query = text
            Component.onCompleted: launcher.arrive()
            Keys.onPressed: event => {
                Island.noteKey();
                const k = event.key, ctrl = event.modifiers & Qt.ControlModifier;
                const alt = event.modifiers & Qt.AltModifier;
                if (k === Qt.Key_Escape && field.text !== "") { field.text = ""; event.accepted = true; return; }
                const edit = Readline.applyReadline(k, event.modifiers, field.text, field.cursorPosition, field.selectionStart, field.selectionEnd);
                if (edit.handled) { field.text = edit.text; field.cursorPosition = edit.cursor; event.accepted = true; return; }
                if (k === Qt.Key_Menu || (k === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
                    const it = list.itemAtIndex(launcher.current);
                    if (it && it.menu && it.menu.enabled) { list.positionViewAtIndex(launcher.current, ListView.Contain); it.menu.popup(it.width * 0.55, it.height / 2); }
                    event.accepted = true;
                    return;
                }
                // The dock row: ←/→ choose a tile (the field is empty there, so
                // the caret has nowhere to go); ⌥1…⌥8 open one from anywhere.
                if (launcher.onDock && field.text === "" && (k === Qt.Key_Left || k === Qt.Key_Right)) {
                    const n = launcher.results[launcher.current].items.length;
                    launcher.dockSel = Math.max(0, Math.min(n - 1, launcher.dockSel + (k === Qt.Key_Right ? 1 : -1)));
                    event.accepted = true;
                    return;
                }
                if (alt && launcher.dockRow && field.text === "" && k >= Qt.Key_1 && k <= Qt.Key_8) {
                    const it = launcher.dockRow.items[k - Qt.Key_1];
                    if (it) { launcher.run(it); event.accepted = true; return; }
                }
                if (launcher.calcMode && launcher.calcKeys(event)) { event.accepted = true; return; }
                const tab = Nav.tabStep(k, event.modifiers);
                if (launcher.pickerMode && (tab || (alt && k >= Qt.Key_1 && k <= Qt.Key_3))) {
                    launcher.pickTabTo(tab === "next" ? Modes.stepPicker(launcher.pickTab, 1) : tab === "previous" ? Modes.stepPicker(launcher.pickTab, -1) : Modes.PICKER_TABS[k - Qt.Key_1].id);
                    event.accepted = true;
                    return;
                }
                if (k === Qt.Key_PageDown || k === Qt.Key_PageUp) launcher.page(k === Qt.Key_PageDown ? 1 : -1);
                else if (!launcher.selectable && launcher.tipSel >= 0 && (k === Qt.Key_Return || k === Qt.Key_Enter)) launcher.tryTip(launcher.tipsRow.tips[launcher.tipSel]);
                else if (k === Qt.Key_Down || tab === "next" || (ctrl && (k === Qt.Key_J || k === Qt.Key_N))) launcher.move(1);
                else if (k === Qt.Key_Up || tab === "previous" || (ctrl && (k === Qt.Key_K || k === Qt.Key_P))) launcher.move(-1);
                else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && Modes.commitOf(launcher.results[launcher.current]) === "hold" && launcher.results[launcher.current].kind === "pkg") {
                    if (!event.isAutoRepeat && launcher.holdPill) launcher.holdPill.begin();
                }
                else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && launcher.results[launcher.current] && launcher.results[launcher.current].kind === "proc") {
                    const r = launcher.results[launcher.current];
                    if (!event.isAutoRepeat) {
                        if ((ctrl || launcher.holdForce || r.end === "hold") && launcher.holdPill) { launcher.holdForce = !!ctrl || launcher.holdForce; launcher.holdPill.begin(); }
                        else launcher.endProc(r, false, false);
                    }
                }
                else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && launcher.results[launcher.current] && launcher.results[launcher.current].kind === "kura" && (ctrl || alt)) {
                    const r = launcher.results[launcher.current];
                    if (ctrl) launcher.kuraFolder(r); else launcher.kuraCopy(r);
                }
                else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && launcher.results[launcher.current] && launcher.results[launcher.current].kind === "file" && (ctrl || (event.modifiers & Qt.AltModifier))) {
                    // A file: Ctrl+↩ its folder, Alt+↩ copy its path.
                    const r = launcher.results[launcher.current];
                    if (ctrl) launcher.fileFolder(r); else launcher.copyPath(r);
                }
                else if (k === Qt.Key_Return || k === Qt.Key_Enter) launcher.run(launcher.results[launcher.current]);
                else return;
                event.accepted = true;
            }
            Keys.onReleased: event => {
                if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !event.isAutoRepeat && launcher.holdPill) launcher.holdPill.end();
            }
            Label {
                visible: !field.text
                anchors.verticalCenter: parent.verticalCenter
                // The hints go first when it can't hold them (200 % Text size).
                text: Theme.textScale >= 1.5 ? "Apps, windows, > commands" : "Search apps, windows, actions    = math   > commands"
                size: Theme.tTitle3
                color: Theme.textTertiary
            }
        }
    }
    Rectangle { x: 0; y: 63; width: parent.width; height: 1; color: Theme.edge(0) }
    Item {
        id: pickerTabs
        visible: launcher.pickerMode
        x: Theme.s5; y: 64
        width: parent.width - Theme.s5 * 2
        height: launcher.tabsH
        Segmented {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(parent.width, implicitWidth)
            label: "Emoji, symbols or glyphs"
            options: Modes.PICKER_TABS.map(t => ({ id: t.id, label: t.label }))
            current: launcher.pickTab
            onPicked: id => { launcher.pickTabTo(id); field.forceActiveFocus(); }
        }
    }

    // ── Results ──────────────────────────────────────────────────────────
    ListView {
        id: list
        x: 8; y: 64 + launcher.tabsH
        width: parent.width - 16
        height: launcher.maxRows * launcher.rowH - launcher.tabsH
        bottomMargin: Theme.s2
        clip: true
        model: launcher.results
        boundsBehavior: Flickable.StopAtBounds
        currentIndex: -1
        highlightFollowsCurrentItem: false
        property Item selRow: null
        FluidHighlight {
            parent: list.contentItem
            target: list.selRow && list.selRow.lit ? list.selRow : null
            instant: true
            inset: 2
            radius: Theme.r2
            fill: Qt.alpha(Theme.accent, 0.18)
            edge: Qt.alpha(Theme.accent, 0.36)
        }

        delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property var menu: rowMenu
            readonly property bool on: index === launcher.current
            readonly property bool header: modelData.kind === "header" || modelData.kind === "tips"
            readonly property bool card: !!modelData.card
            readonly property bool tips: modelData.kind === "tips"
            readonly property bool dock: modelData.kind === "dock"
            width: list.width
            height: tips ? Theme.sp(84) : header ? Theme.sp(30) : card ? Theme.sp(78) : dock ? 100 : launcher.rowH

            // No cascade: the launcher opens many times a day and the island's
            // grow already carries it in (one entrance per container).

            readonly property bool lit: on && !header && !dock
            onLitChanged: if (lit) list.selRow = row
            Component.onCompleted: if (lit) list.selRow = row

            Rectangle {
                anchors.fill: parent
                anchors.margins: Theme.s1 / 2
                radius: Theme.r2
                visible: rowArea.containsMouse && !row.on
                color: Theme.rowHover
            }

            Label {
                visible: row.header && !row.tips
                x: 14; anchors.bottom: parent.bottom; anchors.bottomMargin: 6
                text: row.modelData.name
                size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.textTertiary
                extraTracking: 0.4
            }

            // The calculator's answer: what it read, small; the answer, large.
            Item {
                visible: row.card
                anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
                Label {
                    id: cardSub
                    y: 12
                    width: parent.width - cardNote.implicitWidth - 12
                    elide: Text.ElideRight
                    text: row.modelData.sub || ""
                    size: Theme.tSub; color: Theme.textTertiary
                    tabular: true
                }
                Label {
                    id: cardNote
                    anchors { right: parent.right; baseline: cardSub.baseline }
                    text: row.modelData.note || ""
                    size: Theme.tFootnote; color: Theme.textTertiary
                }
                Label {
                    anchors { left: parent.left; right: parent.right; rightMargin: 90; top: cardSub.bottom; topMargin: 2 }
                    elide: Text.ElideRight
                    text: row.card ? row.modelData.name : ""
                    size: Theme.tTitle1; weight: Theme.wSemibold; rounded: true
                    tabular: true
                }
            }
            // `=` with nothing yet: what it understands, each one a tap away.
            Column {
                visible: row.tips
                anchors { left: parent.left; leftMargin: 14; right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                spacing: 8
                Flow {
                    width: parent.width
                    spacing: 6
                    Label { visible: row.tips && row.modelData.tips.length > 0; text: "Try"; size: Theme.tSub; weight: Theme.wSemibold; color: Theme.textTertiary; topPadding: 4 }
                    Repeater {
                        model: row.tips ? row.modelData.tips : []
                        Rectangle {
                            required property string modelData
                            required property int index
                            readonly property bool chosen: !launcher.selectable && launcher.tipSel === index && launcher.tipsRow === row.modelData
                            width: tipText.implicitWidth + 16; height: Theme.sp(24); radius: height / 2
                            color: tipArea.containsMouse || chosen ? Theme.pillHover : Theme.pill
                            border.width: chosen ? Theme.focusRingW : 1
                            border.color: chosen ? Theme.focusRing : tipArea.containsMouse ? Theme.edge(2) : Theme.edge(1)
                            Label { id: tipText; anchors.centerIn: parent; text: parent.modelData; size: Theme.tSub; color: Theme.textSecondary; tabular: true }
                            MouseArea {
                                id: tipArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: launcher.tryTip(parent.modelData)
                            }
                            Accessible.role: Accessible.Button
                            Accessible.name: "Try " + modelData
                            Accessible.selected: chosen
                            Accessible.onPressAction: launcher.tryTip(modelData)
                        }
                    }
                }
                Label { visible: text !== ""; width: parent.width; elide: Text.ElideRight; text: row.modelData.sub || ""; size: Theme.tFootnote; color: Theme.textTertiary }
            }

            // The shared row (components/ListRow): its icon, the name with the
            // letters you typed in the accent, what it is, and on the chosen
            // row what ↵ does (room for that hint only on that row).
            ListRow {
                z: 1
                visible: !row.header && !row.card && !row.dock
                width: parent.width
                minHeight: launcher.rowH
                lead: Item {
                    id: iconBox
                    anchors.fill: parent
                    readonly property string path: row.modelData.icon ? NotifAdapters.iconSource(row.modelData.icon) : ""
                    IconImage { anchors.fill: parent; visible: iconBox.path !== ""; source: iconBox.path; asynchronous: true }
                    Loader {
                        z: 1
                        anchors.fill: parent
                        id: rowPreview
                        readonly property string path: row.modelData.kind === "kura" ? K.thumbOf(row.modelData.hit, Kura.peekThumbs) : ""
                        active: path !== ""
                        sourceComponent: ClippingRectangle {
                            radius: Theme.r1
                            color: Theme.pill
                            ProgressiveImage {
                                anchors.fill: parent
                                thumb: rowPreview.path
                                sourceSize: Qt.size(Theme.rowMark * 2, Theme.rowMark * 2)
                                fallback: false
                            }
                            ImageEdge { radius: Theme.r1 }
                        }
                    }
                    Rectangle {
                        visible: iconBox.path === ""
                        anchors.fill: parent; radius: Theme.r1
                        color: Theme.pill
                        border.width: 1
                        border.color: Theme.edge(1)
                        ShazamMark {
                            visible: row.modelData.brand === "shazam"
                            anchors.centerIn: parent
                            size: Theme.sp(Theme.glyphL)
                        }
                        Icon {
                            visible: !!row.modelData.mark || row.modelData.kind === "setting"
                            anchors.centerIn: parent
                            name: row.modelData.mark || (row.modelData.kind === "setting" ? row.modelData.glyph || "gear" : "")
                            size: Theme.sp(Theme.glyphM)
                            color: Theme.textSecondary
                        }
                        Text {
                            visible: !row.modelData.mark && !row.modelData.brand && row.modelData.kind !== "setting"
                            textFormat: Text.PlainText
                            anchors.centerIn: parent
                            text: row.modelData.glyph || "\u{f0b2a}"
                            font.family: row.modelData.kind === "calc" ? Theme.fontRounded : row.modelData.kind === "emoji" ? "Noto Color Emoji" : row.modelData.kind === "symbol" ? Theme.fontText : Theme.fontGlyph
                            font.pixelSize: row.modelData.kind === "calc" ? 18 : row.modelData.kind === "emoji" ? 22 : row.modelData.kind === "symbol" ? Theme.sp(Theme.tTitle3) : 17
                            color: Theme.textSecondary
                        }
                    }
                }
                titleFormat: row.modelData.pos && row.modelData.pos.length ? Text.StyledText : Text.PlainText
                title: row.modelData.pos && row.modelData.pos.length ? launcher.marked(row.modelData.name, row.modelData.pos) : (row.modelData.name || "")
                titleSize: row.modelData.kind === "calc" ? 17 : Theme.tCallout
                titleWeight: Theme.wMedium
                titleRounded: row.modelData.kind === "calc"
                sub: row.modelData.sub || ""
                subSize: Theme.tSub
                forceStacked: false
                trailOpacity: row.on || (row.modelData.kind === "kura" && !!row.modelData.pill) ? 1 : 0
                trail: Item {
                    readonly property bool showPill: row.modelData.kind === "kura" && !!row.modelData.pill && !row.on
                    implicitWidth: row.modelData.kind === "kura" ? Math.max(kuraPill.implicitWidth, hint.implicitWidth) : hint.implicitWidth
                    implicitHeight: Math.max(showPill ? kuraPill.implicitHeight : 0, hint.implicitHeight)
                    KindPill {
                        id: kuraPill
                        visible: parent.showPill
                        anchors.centerIn: parent
                        text: row.modelData.pill || ""
                    }
                    Row {
                        id: hint
                        visible: !parent.showPill
                        anchors.centerIn: parent
                        spacing: 8
                    readonly property bool proc: row.modelData.kind === "proc"
                    readonly property bool removes: row.modelData.kind === "pkg" && Modes.commitOf(row.modelData) === "hold"
                    readonly property bool held: removes || (proc && (row.modelData.end === "hold" || (row.on && launcher.holdForce)))
                    Icon {
                        visible: hint.proc && row.modelData.end === "none"
                        anchors.verticalCenter: parent.verticalCenter
                        name: "lock-simple"
                        size: Theme.sp(Theme.glyphS)
                        color: Theme.textTertiary
                    }
                    Label {
                        visible: !hint.held && !(hint.proc && row.modelData.end === "none")
                        anchors.verticalCenter: parent.verticalCenter
                        text: Modes.verbOf(row.modelData)
                        size: Theme.tSub
                        color: Theme.textSecondary
                    }
                    KeyCap { visible: !hint.held && !(hint.proc && row.modelData.end === "none"); anchors.verticalCenter: parent.verticalCenter; text: "↵" }
                    HoldPill {
                        id: endPill
                        visible: row.on && (hint.removes || (hint.proc && row.modelData.end !== "none" && (hint.held || holding)))
                        activeFocusOnTab: false
                        anchors.verticalCenter: parent.verticalCenter
                        implicitHeight: Theme.sp(28)
                        size: Theme.tSub
                        text: launcher.holdForce && row.on ? "Hold to force quit" : Theme.textScale >= 1.5 ? "Hold" : hint.removes ? "Hold to remove" : "Hold to end"
                        settledText: hint.removes ? "Removing" : ""
                        enabled: hint.removes || (hint.proc && row.modelData.end !== "none")
                        readonly property bool mine: row.lit
                        onMineChanged: if (mine) launcher.holdPill = endPill; else if (launcher.holdPill === endPill) { end(); launcher.holdPill = null; }
                        Component.onCompleted: if (mine) launcher.holdPill = endPill
                        Component.onDestruction: if (launcher.holdPill === endPill) launcher.holdPill = null
                        onHoldingChanged: if (!holding && !fired) launcher.holdForce = false
                        onConfirmed: {
                            if (hint.removes) { launcher.runPkg(row.modelData, true); return; }
                            launcher.endProc(row.modelData, launcher.holdForce, true);
                            launcher.holdForce = false;
                        }
                    }
                    }
                }
            }
            // The dock: tiles of icon + name; the chosen one lit like a row.
            Row {
                visible: row.dock
                anchors { left: parent.left; leftMargin: 6; verticalCenter: parent.verticalCenter }
                spacing: 4
                Repeater {
                    model: row.dock ? row.modelData.items : []
                    delegate: Item {
                        id: tile
                        required property var modelData
                        required property int index
                        readonly property bool chosen: row.on && launcher.dockSel === index
                        width: Math.floor((list.width - 12 - 7 * 4) / 8); height: 92
                        Accessible.role: Accessible.Button
                        Accessible.name: modelData.name + " (Alt+" + (index + 1) + ")"
                        Rectangle {
                            anchors.fill: parent
                            radius: Theme.r2
                            color: tile.chosen ? Qt.alpha(Theme.accent, 0.18) : Theme.wash(2)
                            border.width: 1
                            border.color: tile.chosen ? Qt.alpha(Theme.accent, 0.38) : Theme.edge(1)
                            opacity: tile.chosen ? 1 : tileArea.containsMouse ? 0.85 : 0     // instant, like the rows
                        }
                        Item {
                            id: tileIcon
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 10; width: 36; height: 36
                            readonly property string path: tile.modelData.icon ? NotifAdapters.iconSource(tile.modelData.icon) : ""
                            IconImage { anchors.fill: parent; visible: tileIcon.path !== ""; source: tileIcon.path; asynchronous: true }
                            Label { visible: tileIcon.path === ""; anchors.centerIn: parent; text: (tile.modelData.name || "?").charAt(0); size: Theme.tTitle3; weight: Theme.wSemibold; color: Theme.textSecondary }
                        }
                        Label {
                            anchors { left: parent.left; right: parent.right; leftMargin: 4; rightMargin: 4; top: tileIcon.bottom; topMargin: 7 }
                            horizontalAlignment: Text.AlignHCenter
                            // Two lines before a name is cut ("T3 Code Nightly" was "T3 Code N…").
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            lineHeight: 0.95
                            elide: Text.ElideRight
                            text: tile.modelData.name
                            size: Theme.tFootnote
                            color: tile.chosen ? Theme.textPrimary : Theme.textSecondary
                        }
                        MouseArea {
                            id: tileArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: launcher.run(tile.modelData)
                        }
                        Accessible.selected: tile.chosen
                        Accessible.onPressAction: launcher.run(tile.modelData)
                    }
                }
            }
            MouseArea {
                id: rowArea
                anchors.fill: parent
                enabled: !row.header && !row.dock
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: row.activate()
            }
            function activate() {
                if (Modes.commitOf(modelData) === "hold") launcher.current = index;
                else launcher.run(modelData);
            }
            // Right-click: what the keys do, for the pointer too (⌃↵ force
            // quit, a file's folder and path). Ending asks twice either way.
            ContextMenu {
                id: rowMenu
                target: row
                bounds: launcher
                enabled: !row.header && !row.dock && !row.tips
                title: row.modelData.name || ""
                readonly property bool proc: row.modelData.kind === "proc"
                readonly property bool file: row.modelData.kind === "file"
                readonly property bool kura: row.modelData.kind === "kura"
                readonly property bool endable: proc && row.modelData.end !== "none"
                ContextMenuItem {
                    visible: !rowMenu.proc || rowMenu.endable
                    text: Modes.verbOf(row.modelData) || "Open"
                    glyph: rowMenu.proc ? "\u{f0156}" : "\u{f03cc}"
                    shortcut: Modes.commitOf(row.modelData) === "hold" ? "Hold ↵" : "↵"
                    onTriggered: row.activate()
                }
                ContextMenuItem {
                    visible: rowMenu.endable
                    text: "Force quit"
                    glyph: "\u{f0a7a}"
                    shortcut: "Hold Ctrl+↵"
                    variant: "destructive"
                    onTriggered: { launcher.current = row.index; launcher.holdForce = true; field.forceActiveFocus(); }
                }
                ContextMenuItem { visible: rowMenu.file; text: "Open enclosing folder"; glyph: "\u{f024b}"; shortcut: "Ctrl+↵"; onTriggered: launcher.fileFolder(row.modelData) }
                // The rehearsal stages a row's menu: menuAt (-2: the first result that has one).
                Component.onCompleted: {
                    const at = launcher.menuAt === -2 ? launcher.results.findIndex(r => ["header", "tips", "dock"].indexOf(r.kind) < 0) : launcher.menuAt;
                    if (at >= 0 && at === row.index && rowMenu.enabled) Qt.callLater(() => { if (typeof rowMenu.popup === "function") rowMenu.popup(row.width * 0.55, row.height / 2); });
                }
                ContextMenuItem { visible: rowMenu.file; text: "Copy path"; glyph: "\u{f018f}"; shortcut: "Alt+↵"; onTriggered: launcher.copyPath(row.modelData) }
                ContextMenuItem { visible: rowMenu.kura && !!row.modelData.onDisk; text: "Show in folder"; glyph: "\u{f024b}"; shortcut: "Ctrl+↵"; onTriggered: launcher.kuraFolder(row.modelData) }
                ContextMenuItem { visible: rowMenu.kura; text: row.modelData.onDisk ? "Copy path" : "Copy text"; glyph: "\u{f018f}"; shortcut: "Alt+↵"; onTriggered: launcher.kuraCopy(row.modelData) }
            }
            // A result as a screen reader reads it (the dock's tiles name themselves).
            Accessible.role: row.header || row.dock ? Accessible.Grouping : Accessible.ListItem
            Accessible.name: row.modelData.kind === "header" ? (row.modelData.name || "") : row.tips ? "Try" : row.dock ? "Apps" : (row.modelData.name || "")
            Accessible.description: row.header || row.dock ? "" : (row.modelData.sub || row.modelData.note || "")
            Accessible.selected: row.on && !row.header && !row.dock
            Accessible.onPressAction: if (!row.header && !row.dock) row.activate()
        }

        Label {
            visible: launcher.selectable === 0 && launcher.query.trim() !== "" && !launcher.calcMode && !launcher.results.some(r => r.kind === "tips" && !!r.sub)
            anchors.centerIn: parent
            text: launcher.emptyNote || "No results for “" + launcher.query.trim() + "”"
            size: Theme.tBody
            color: Theme.textTertiary
        }
    }
    ScrollFade { flickable: list }
    ScrollHint { flickable: list; inside: true }
    Loader {
        active: launcher.calcMode && Island.calcTape.length > 0
        x: list.x
        y: list.y + Math.min(list.height, list.contentHeight) + Theme.s2
        width: list.width
        height: Math.max(0, list.height - Math.min(list.height, list.contentHeight) - Theme.s2)
        sourceComponent: CalcTape {
            tape: Island.calcTape
            selected: launcher.tapeSel
            onCopied: entry => launcher.copyCalc(entry.value)
            onStepped: by => launcher.recall(by)
        }
    }

    // ── Footer ───────────────────────────────────────────────────────────
    Rectangle { x: 0; y: parent.height - launcher.footH; width: parent.width; height: 1; color: Theme.edge(0) }
    Item {
        anchors { left: parent.left; right: parent.right; leftMargin: 20; rightMargin: 20; bottom: parent.bottom; bottomMargin: Theme.s5 }
        height: Theme.sp(20)
        Row {
            anchors { left: parent.left; right: countLbl.text !== "" ? countLbl.left : parent.right; rightMargin: countLbl.text !== "" ? Theme.s2 : 0; verticalCenter: parent.verticalCenter }
            clip: true
            spacing: 16
            Repeater {
                readonly property var cur: launcher.results[launcher.current] || null
                model: Modes.hints({ query: launcher.query, row: cur, onDock: launcher.onDock, tips: !launcher.selectable && !!launcher.tipsRow, textScale: Theme.textScale, tape: Island.calcTape.length > 0 })
                Row {
                    required property var modelData
                    spacing: 6
                    KeyCap { anchors.verticalCenter: parent.verticalCenter; text: parent.modelData[0] }
                    Label { anchors.verticalCenter: parent.verticalCenter; text: parent.modelData[1]; size: Theme.tFootnote; color: Theme.textTertiary }
                }
            }
        }
        Label {
            id: countLbl
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            text: launcher.query && !launcher.procMode ? launcher.selectable + (launcher.selectable === 1 ? " result" : " results") : ""
            size: Theme.tSub
            color: Theme.textTertiary
        }
    }
}
