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

FocusScope {
    id: launcher
    focus: true

    property string query: ""

    // ── Files (fd over your home), a moment after you stop typing ────────
    readonly property string home: Quickshell.env("HOME") || ""
    property var fileHits: []
    onQueryChanged: {
        fileHits = [];
        // Not for a mode, nor "kill …" / "port …" (the process list).
        if (query.trim().length >= 3 && !/^[:;=>!+]/.test(query) && !/^\s*(?:kill(?:all)?|pkill|force[ -]?quit|(?:free\s+)?port)\s+\S/i.test(query)) fileSoon.restart(); else fileSoon.stop();
        // Math the calculator can't read goes to qalc, a moment after you stop typing.
        if (hasQalc && !calcHit && Calc.looksLikeMath(query)) qalcSoon.restart();
        else { qalcSoon.stop(); qalcOut = ""; qalcFor = ""; }
    }
    Timer { id: fileSoon; interval: 160; onTriggered: { files.want = launcher.query.trim(); files.running = false; files.running = true; } }
    Process {
        id: files
        property string want: ""
        // The query is an argument ("$1"), never part of the command.
        command: ["sh", "-c", "cd \"$HOME\" && timeout 1.5 fd --ignore-case --max-results 8 --max-depth 6 --exclude node_modules --exclude .cache --exclude .git --exclude .local/share/Steam --exclude .npm --exclude .cargo --exclude .rustup -- \"$1\" 2>/dev/null", "sh", launcher.query.trim()]
        stdout: StdioCollector {
            onStreamFinished: {
                if (files.want !== launcher.query.trim()) return;
                launcher.fileHits = text.split("\n").filter(x => x).map(rel => {
                    const isDir = rel.endsWith("/");
                    const clean = rel.replace(/\/$/, "");
                    const cut = clean.lastIndexOf("/");
                    return { kind: "file", path: launcher.home + "/" + clean, dir: isDir, name: cut >= 0 ? clean.slice(cut + 1) : clean,
                             sub: "~/" + (cut >= 0 ? clean.slice(0, cut) : ""), glyph: isDir ? "\u{f024b}" : "\u{f0214}" };
                })
            }
        }
    }
    // Claude / Codex in the folder of the window you came from (bin/kuwai-agent).
    function agentHere(name) {
        const t = Hyprland.activeToplevel;
        const pid = t && t.lastIpcObject && t.lastIpcObject.pid ? String(t.lastIpcObject.pid) : "";
        Island.close();
        Apps.run([Paths.bin + "/kuwai-agent", name, pid]);
    }
    property int current: 0
    property var lastPointer: null
    property bool pointerPicked: false
    // A length that holds text grows with Text size (at 200 % the rows ran into each other).
    readonly property int rowH: Theme.sp(50)
    // Seven rows at 100 %; as rows grow with Text size, fewer of them, so the
    // launcher stays the height the island can give it.
    readonly property int maxRows: Math.max(3, Math.floor(350 / rowH))
    readonly property int footH: Theme.sp(46)   // its hints grow with the text too

    // A fixed height: a launcher is used a hundred times a day, so it never
    // resizes under your typing (Raycast doesn't either).
    implicitWidth: Theme.panelM
    implicitHeight: 64 + maxRows * rowH + footH

    // ── Frecency (kept by the Island service, which outlives this panel) ─
    function frecency(id) { return Island.frecency(id); }
    function used(id) { Island.used(id); }

    // ── Sources ──────────────────────────────────────────────────────────
    readonly property var apps: DesktopEntries.applications.values.filter(e => !e.noDisplay)
    property var defaultApps: ({})
    Process {
        running: true
        command: ["sh", "-c", 'for x in terminal:x-scheme-handler/terminal browser:x-scheme-handler/http files:inode/directory; do n=${x%%:*}; m=${x#*:}; printf "%s " "$n"; xdg-mime query default "$m" 2>/dev/null; done']
        stdout: StdioCollector {
            onStreamFinished: {
                const found = {};
                for (const line of text.split("\n")) {
                    const parts = line.trim().split(/\s+/);
                    if (parts.length === 2 && parts[1]) found[parts[0]] = parts[1];
                }
                launcher.defaultApps = found;
            }
        }
    }
    function desktopEntry(id) {
        if (!id) return null;
        const clean = String(id).replace(/\.desktop$/, "");
        return DesktopEntries.byId(id) || DesktopEntries.byId(clean) || DesktopEntries.heuristicLookup(clean);
    }
    function configuredApps() {
        const choices = {
            terminal: [defaultApps.terminal, "kitty", "com.mitchellh.ghostty", "ghostty", "foot", "alacritty", "wezterm", "org.kde.konsole"],
            browser: [defaultApps.browser, "zen-browser", "zen", "firefox", "google-chrome", "chromium", "brave-browser"],
            files: [defaultApps.files, "org.gnome.Nautilus", "nautilus", "org.kde.dolphin", "dolphin", "thunar"]
        };
        const out = [], seen = {};
        for (const kind of ["terminal", "browser", "files"]) {
            for (const id of choices[kind]) {
                const e = desktopEntry(id);
                if (e && !e.noDisplay && !seen[e.id]) {
                    seen[e.id] = true;
                    out.push({ kind: "app", entry: e, name: e.name, sub: e.genericName || e.comment || "", icon: e.icon });
                    break;
                }
            }
        }
        return out;
    }
    property var have: ({})
    Process {
        running: true
        command: ["sh", "-c", 'k=$(command -v kittymux >/dev/null && echo y); for c in claude codex; do [ -n "$k" ] && command -v "$c" >/dev/null && echo "$c"; done; for d in "${XDG_DATA_HOME:-$HOME/.local/share}/applications" /usr/share/applications; do ls "$d" 2>/dev/null; done | grep -qi "t3" && echo t3; true']
        stdout: StdioCollector { onStreamFinished: { const h = {}; for (const w of text.split("\n")) if (w) h[w] = true; launcher.have = h; } }
    }
    readonly property var actions: [
        { name: "Lock Screen", sub: "Lock now", glyph: "\u{f033e}", run: () => Quickshell.execDetached(["loginctl", "lock-session"]) },
        { name: "Power", sub: "Sleep, restart, shut down", glyph: "\u{f0425}", run: () => Qt.callLater(() => Island.open("power", Island.screen, "key")), keep: true },
        { name: "Settings", sub: "Bar, clock, notifications, motion", glyph: "\u{f0493}", run: () => Qt.callLater(() => Island.open("settings", Island.screen, "key")), keep: true },
        { name: "Themes", sub: "Switch the theme or the wallpaper", glyph: "\u{f03d8}", run: () => Qt.callLater(() => { Island.themeMode = "themes"; Island.open("theme", Island.screen, "key"); }), keep: true },
        { name: "System", sub: "CPU, memory by app, GPU, game mode, caffeine", also: "vitals", glyph: "\u{f0ee0}", run: () => Qt.callLater(() => Island.open("system", Island.screen, "key")), keep: true },
        { name: "Keyboard Shortcuts", sub: "Every Hyprland and kuwai shortcut", glyph: "\u{f030c}", run: () => Qt.callLater(() => Island.open("keys", Island.screen, "key")), keep: true },
        { name: "Calendar", sub: "This month", glyph: "\u{f00ed}", run: () => Qt.callLater(() => Island.open("calendar", Island.screen, "key")), keep: true },
        { name: "Clipboard", sub: "History and pins", glyph: "\u{f014c}", run: () => Clipboard.toggle("all") },
        { name: "Screen Recording", sub: "Choose a screen, audio and frame rate", glyph: "\u{f044a}", run: () => Clipboard.recordKey() },
        { name: "Screenshot", sub: "Pick an area or a window, then annotate", glyph: "\u{f0104}", run: () => Apps.run([Paths.bin + "/kuwai-shot", "area"]) },
        { name: "Notifications", sub: "The centre", glyph: "\u{f009a}", run: () => Notifs.toggleCenter("notifications", "key") },
        { name: "Claude here", need: "claude", sub: "Claude Code in this folder, as a kittymux tab", glyph: "\u{f06a9}", run: () => launcher.agentHere("claude") },
        { name: "Codex here", need: "codex", sub: "Codex in this folder, as a kittymux tab", glyph: "\u{f06a9}", run: () => launcher.agentHere("codex") },
        { name: "Agents", sub: "Every kitty pane and T3 thread, the model each runs", glyph: "\u{f0e7b}", run: () => Qt.callLater(() => Island.open("agents", Island.screen, "key")), keep: true },
        { name: "Agent Usage", sub: "What each account has left, and when it resets", glyph: "\u{f029a}", run: () => Qt.callLater(() => Island.open("usage", Island.screen, "key")), keep: true },
        { name: "Idle Projects", sub: "What sweep could free, and the old projects holding it", glyph: "\u{f00e2}", run: () => Qt.callLater(() => Island.open("sweep", Island.screen, "key")), keep: true },
        { name: "Now Playing", sub: "The player, its queue and the output", glyph: "\u{f075a}", run: () => Qt.callLater(() => Island.open("media", Island.screen, "key")), keep: true },
        { name: "T3 Code", need: "t3", sub: "Open T3 Code · its threads are in Agents", glyph: "\u{f0a1e}", run: () => T3Code.focus() },
        { name: "Bluetooth", sub: "Pair, connect, forget · in Controls", glyph: "\u{f00af}", run: () => Qt.callLater(() => Island.open("bluetooth", Island.screen, "key")), keep: true },
        { name: "Cleanup", sub: "Skills your agents never use, what they cost each session · leftovers on disk", glyph: "\u{f00e2}", run: () => Qt.callLater(() => Island.open("cleanup", Island.screen, "key")), keep: true },
        { name: "Software Update", sub: "Review and install updates", glyph: "\u{f06b0}", run: () => Qt.callLater(() => Island.open("updates", Island.screen, "key")), keep: true },
        { name: "Update in a terminal", sub: "sysup", glyph: "\u{f018d}", run: () => Updates.terminal() },
        { name: "Do Not Disturb", sub: Notifs.dnd ? "On: turn off" : "Off: turn on", glyph: "\u{f0594}", run: () => { Notifs.toggleUserDnd(); } },
        { name: "Sound", sub: "Outputs, inputs, the microphone", glyph: "\u{f057e}", run: () => Notifs.toggleCenter("sound", "key") },
        { name: "Focus mode", sub: "Desktop mode: opaque windows, glass on the shell only", also: "desktop mode", glyph: "\u{f0f49}", run: () => Apps.run([Paths.bin + "/kuwai", "mode", "focus"]) },
        { name: "Default mode", sub: "Desktop mode: the theme as designed, per-app translucency", also: "desktop mode", glyph: "\u{f0f49}", run: () => Apps.run([Paths.bin + "/kuwai", "mode", "default"]) },
        { name: "Glass mode", sub: "Desktop mode: liquid glass, translucent windows", also: "desktop mode", glyph: "\u{f0f49}", run: () => Apps.run([Paths.bin + "/kuwai", "mode", "glass"]) },
        { name: "Gaming mode", sub: "Desktop mode: nothing between you and the frame", also: "desktop mode", glyph: "\u{f0eb5}", run: () => Apps.run([Paths.bin + "/kuwai", "mode", "gaming"]) },
        { name: "Battery mode", sub: "Desktop mode: light effects, longer battery", also: "desktop mode", glyph: "\u{f0079}", run: () => Apps.run([Paths.bin + "/kuwai", "mode", "battery"]) },
        { name: "Controls", sub: "Wi-Fi, Bluetooth, Do Not Disturb, brightness, sound · Super+Ctrl+Space", glyph: "\u{f0493}", run: () => Notifs.toggleCenter("controls", "key") },
        { name: "Wi-Fi", sub: "Networks, join one · Super+Ctrl+Alt+W", glyph: "\u{f05a9}", run: () => Notifs.openControls("wifi") },
        // vicinae's names for them (it went on 11-05), so the habit still works.
        { name: "Kill Process", sub: "End an app or a process · or type kill zen", glyph: "\u{f0675}", run: () => launcher.enterMode("! "), keep: true },
        { name: "Kill Port", sub: "Free a port, or type kill 3000", glyph: "\u{f0675}", run: () => launcher.enterMode("! :"), keep: true }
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
        const h = Calc.evaluate(query, fx);
        if (h && (h.pending || h.rates) && (!fx || Date.now() - fx.time > 12 * 3600 * 1000) && !fxFetch.running)
            Qt.callLater(() => { fxFetch.running = true; });
        return h;
    }
    property bool hasQalc: false
    Process { running: true; command: ["sh", "-c", "command -v qalc >/dev/null"]; onExited: code => launcher.hasQalc = code === 0 }
    property string qalcFor: ""
    property string qalcOut: ""
    readonly property bool calcMode: /^\s*=/.test(query)
    Timer { id: qalcSoon; interval: 140; onTriggered: { qalc.running = false; launcher.qalcFor = launcher.query; qalc.running = true; } }
    Process {
        id: qalc
        // The text is an argument ("$1"), never part of the command.
        command: ["sh", "-c", "timeout 1.5 qalc -t -- \"$1\" 2>/dev/null", "sh", launcher.query.trim().replace(/^=\s*/, "")]
        stdout: StdioCollector {
            onStreamFinished: {
                launcher.qalcOut = Calc.qalcAnswer(launcher.qalcFor, text);
            }
        }
    }
    readonly property var calcRow: calcHit && !calcHit.pending
        ? { kind: "calc", card: true, name: calcHit.value, sub: calcHit.expr + " =", note: calcHit.note || "" }
        : calcHit && calcHit.pending ? { kind: "calc", card: true, name: "…", sub: calcHit.expr + " =", note: calcHit.note }
        : qalcOut && qalcFor === query ? { kind: "calc", card: true, name: qalcOut, sub: query.trim().replace(/^=\s*/, "") + " =", note: "qalc" }
        : null
    readonly property var modes: [
        { name: "Calculator", sub: "Math, units, currencies", prefix: "= ", glyph: "=" },
        { name: "Emoji", sub: "Search by name, type it", prefix: ":", glyph: "\u{f0785}" },
        { name: "Glyphs", sub: "Nerd Font symbols", prefix: ";", glyph: "\u{f0f3c}" },
        { name: "Processes", sub: "What's using the most · end one · free a port (! 3000)", prefix: "!", glyph: "\u{f0675}" },
        { name: "Packages", sub: "Search Arch and the AUR · install or remove (+ firefox)", prefix: "+ ", glyph: "\u{f03d7}" }
    ]
    readonly property var modePills: [
        { mark: "=", prefix: "= ", label: "Calculator" }, { mark: ":", prefix: ":", label: "Emoji" },
        { mark: ";", prefix: ";", label: "Glyphs" }, { mark: "!", prefix: "!", label: "Processes" },
        { mark: "+", prefix: "+ ", label: "Packages" }, { mark: ">", prefix: "> ", label: "Every mode" }
    ]

    // ── `!`: processes and ports (bin/kuwai-procs) ──
    // Empty: who's using the most right now. A name: what matches. A number
    // (3000, :5173): what listens there. ↵ arms a row ("↵ again to end it"),
    // ↵ again ends it (SIGTERM); ⌃↵ forces it (SIGKILL), armed the same way.
    // Only your own processes; anything else says why not.
    // Also in words, as vicinae had them: "kill zen", "pkill node", "force
    // quit zen", "kill port 3000", "kill 3000", "port 3000", "free port 3000".
    // ("port" only before a number: "port forwarding" stays a search.)
    readonly property var procWords: /^\s*(?:kill(?:all)?|pkill|force[ -]?quit)\s+(?:port\s+)?(\S.*)$/i.exec(query)
        || /^\s*(?:free\s+)?port\s+(:?\d{1,5})\s*$/i.exec(query)
    readonly property bool pkgMode: /^\s*\+/.test(query)
    readonly property string pkgQuery: pkgMode ? query.replace(/^\s*\+\s*/, "") : ""
    property var pkgHits: []
    property bool pkgLoaded: false
    property string armedPkg: ""
    property string pkgNote: ""
    onPkgQueryChanged: { armedPkg = ""; pkgNote = ""; pkgLoaded = false; if (pkgMode) pkgSoon.restart(); }
    Timer { id: pkgSoon; interval: 350; onTriggered: { if (launcher.pkgQuery.trim().length < 2) { launcher.pkgHits = []; return; } pkgSearch.running = false; pkgSearch.running = true; } }
    Process {
        id: pkgSearch
        command: [Paths.bin + "/kuwai-pkgs", "search", launcher.pkgQuery.trim()]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text.trim()) { launcher.pkgNote = launcher.pkgHits.length ? "" : "Couldn't search packages (is pacman there?)"; launcher.pkgLoaded = true; return; }
                try { launcher.pkgHits = JSON.parse(text) || []; } catch (e) { launcher.pkgHits = []; }
                launcher.pkgLoaded = true;
            }
        }
    }
    Process {
        id: pkgRun
        property string who: ""
        stdout: StdioCollector {
            onStreamFinished: {
                let r = {};
                try { r = JSON.parse(text); } catch (e) {}
                launcher.pkgNote = r.ok ? "" : "Couldn't open a terminal for " + pkgRun.who + ": " + (r.why || "unknown");
                if (r.ok) Island.close();
            }
        }
    }
    function runPkg(r) {
        const p = r.pkg;
        if (p.aur && !p.installed) { armedPkg = ""; Updates.requestInstall(p.name); return; }
        if (armedPkg !== p.name) { armedPkg = p.name; return; }
        armedPkg = "";
        pkgRun.who = p.name;
        pkgRun.command = [Paths.bin + "/kuwai-pkgs", p.installed ? "remove" : "install", p.name];
        pkgRun.running = true;
    }
    property var providers: []
    Process {
        running: true
        command: [Paths.bin + "/kuwai-ext", "providers"]
        stdout: StdioCollector { onStreamFinished: { try { const p = JSON.parse(text) || []; if (p.length) launcher.providers = p; } catch (e) {} } }
    }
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
    readonly property bool procMode: /^\s*!/.test(query) || !!procWords
    readonly property string procQuery: /^\s*!/.test(query) ? query.replace(/^\s*!\s*/, "") : procWords ? procWords[1] : ""
    readonly property string procNeedle: procQuery.trim()
    readonly property bool portMode: procMode && (procNeedle === ":" || procNeedle.indexOf(":") === 0 || /^\d{1,5}$/.test(procNeedle))
    property bool portsWatched: false
    function syncPortsWatch() {
        if (procMode && !portsWatched) { Ports.watch(); portsWatched = true; }
        else if (!procMode && portsWatched) { Ports.unwatch(); portsWatched = false; }
    }
    property bool hoverPort: false
    readonly property bool keyPort: procMode && !!results[current] && results[current].kind === "port"
    function syncPortHold() { Ports.hold = procMode && (keyPort || hoverPort); }
    onKeyPortChanged: syncPortHold()
    onHoverPortChanged: syncPortHold()
    Component.onCompleted: syncPortsWatch()
    Component.onDestruction: { Ports.hold = false; if (portsWatched) Ports.unwatch(); }
    function enterMode(prefix) { field.text = prefix; field.cursorPosition = prefix.length; }
    property var procHits: []
    property bool procLoaded: false
    property int armedPid: 0
    property bool armedForce: false
    property string procNote: ""          // the last end's outcome, said in the list
    property bool procError: false
    onProcQueryChanged: { armedPid = 0; procNote = ""; if (procMode && !portMode) procSoon.restart(); }
    onProcModeChanged: { syncPortsWatch(); syncPortHold(); if (procMode) { procLoaded = false; procError = false; procSoon.restart(); } }
    Timer { id: procSoon; interval: 180; onTriggered: { if (!launcher.portMode) { procs.running = false; procs.running = true; } } }
    // While it's open on the empty list, the numbers stay current (only then).
    Timer { interval: 2500; repeat: true; running: launcher.procMode && !launcher.portMode && launcher.armedPid === 0; onTriggered: if (!procs.running) procs.running = true }
    Process {
        id: procs
        command: [Paths.bin + "/kuwai-procs", launcher.procQuery]
        stdout: StdioCollector {
            onStreamFinished: {
                try { launcher.procHits = JSON.parse(text) || []; launcher.procError = false; }
                catch (e) { launcher.procHits = []; launcher.procError = true; }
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
                launcher.procNote = !r.ok ? "Couldn't end " + procEnd.who + ": " + (r.why || "unknown")
                    : r.gone === false ? procEnd.who + ": " + r.why : "Ended " + procEnd.who + (r.why ? " (" + r.why + ")" : "");
                launcher.armedPid = 0;
                procSoon.restart();
            }
        }
    }
    // A file's other two answers (⌃↵, ⌥↵; and its row's menu).
    // What ↵ does to a result, as its row and its menu say it.
    readonly property var verbs: ({ app: "Open", window: "Focus", action: "Run", calc: "Copy", mode: "Use", emoji: "Type", glyph: "Type", file: "Open", web: "Search", timer: "Start", pkg: "Install", proc: "Stop", port: "Stop" })
    function enterVerb(r) { return r ? verbs[r.kind] || "Open" : "Open"; }
    property int menuAt: -1                       // a row whose menu is open (the rehearsal stages it)
    function fileFolder(r) { Apps.open(r.dir ? r.path : r.path.slice(0, r.path.lastIndexOf("/"))); Island.close(); }
    function copyPath(r) { Quickshell.execDetached(["wl-copy", "--", r.path]); Island.close(); }
    function procLabel(p) { return (p.app && p.app.toLowerCase() !== p.name.toLowerCase() ? p.app + " · " : "") + p.name; }
    function endProc(r, force) {
        if (!r || r.kind !== "proc") return;
        const p = r.proc;
        if (!p.mine || !p.pid) { procNote = p.pid ? procLabel(p) + " belongs to " + p.user + " (needs sudo)" : "Its owner can't be seen from here: " + (p.addr || ""); return; }
        if (p.protected) { procNote = procLabel(p) + " keeps your session running; it isn't ended from here"; return; }
        if (armedPid !== p.pid || armedForce !== force) { armedPid = p.pid; armedForce = force; return; }
        procEnd.who = (p.group ? p.app : procLabel(p)) + " (" + p.pid + ")";
        procEnd.command = [Paths.bin + "/kuwai-procs", "--end", String(p.pid)].concat(p.start ? ["--start", String(p.start)] : []).concat(force ? ["--force"] : []);
        procEnd.running = true;
    }

    function portsList() { return Ports.shown.map(k => Ports.snap.rows[k]).filter(r => r); }
    function portMatch(r, n) {
        const q = n.replace(/^:/, "").trim().toLowerCase();
        if (!q) return true;
        if (/^\d{1,5}$/.test(q)) return String(r.port) === q;
        return [r.project, r.what, r.proc, r.agent, r.parentApp].some(x => String(x || "").toLowerCase().indexOf(q) >= 0);
    }
    function portRows() {
        return portsList().filter(r => portMatch(r, procNeedle)).map(r => ({
            kind: "port", port: r, proc: { pid: r.pid, start: r.start, mine: true, name: r.proc, app: r.parentApp || r.proc },
            name: ":" + r.port + " · " + r.title,
            sub: Ports.armedKey === r.key
                ? (Ports.armedAction === "force" ? "Shift+↵ again to force stop" : "↵ again to stop · Shift+↵ to force")
                : [r.scope === "lan" ? "LAN" : "", r.what && r.what !== r.title ? r.what : "", r.agent, r.memText].filter(Boolean).join(" · "),
            glyph: r.monogram,
            armed: Ports.armedKey === r.key
        }));
    }
    function endPort(r, force) {
        if (!r || r.kind !== "port") return;
        Ports.press(r.port.key, force ? "force" : "stop", r.port.title);
    }
    function procRows() {
        const mb = n => Sizes.bytes(Sizes.fromMiB(n));
        // An app of many processes comes first as one row ({group: N}): its
        // main process, so ending it closes the app with every tab and helper.
        return procHits.map(p => ({
            kind: "proc", proc: p, name: p.group ? p.app : procLabel(p),
            sub: (armedPid === p.pid ? (armedForce ? "Ctrl+↵ again to force it to quit" : "↵ again to end it · Ctrl+↵ to force") + " · "
                                     : "")
                 + (p.group ? "The whole app · " + p.group + " processes · " : "")
                 + (p.pid ? (p.cpu >= 1 ? Math.round(p.cpu) + "% CPU · " : "") + mb(p.memMB) + " · pid " + p.pid : (p.proto || "") + " " + (p.addr || ""))
                 + (p.ports && p.ports.length ? " · :" + p.ports.slice(0, 3).join(" :") : "")
                 + (p.mine ? "" : " · " + p.user),
            glyph: p.ports && p.ports.length ? "\u{f0318}" : p.cpu >= 25 ? "\u{f061a}" : "\u{f0614}",
            armed: armedPid === p.pid
        }));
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
        const n = String(name || "").toLowerCase();
        let best = null, pos = [];
        const m = Clipboard.fuzzy(needle, n);
        if (m) {
            // Contiguous and at a word start beats scattered letters.
            const at = n.indexOf(needle);
            best = m.score + (at === 0 ? 60 : at > 0 && /[\s\-_.]/.test(n[at - 1]) ? 40 : at > 0 ? 15 : 0);
            pos = at >= 0 ? Array.from({ length: needle.length }, (_, k) => at + k) : m.pos;
        }
        for (const f of others || []) {
            const t = String(f || "").toLowerCase();
            const at = t.search(new RegExp("(^|[\\s\\-_.,;])" + needle.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")));
            if (at >= 0 && (best === null || 18 * needle.length > best)) best = Math.max(best || 0, 18 * needle.length);
        }
        return best === null ? null : { score: best, pos: pos };
    }

    readonly property bool filesBusy: fileSoon.running || files.running
    readonly property bool asyncLoading: (procMode && !portMode && !procLoaded) || (portMode && Ports.phase === "loading") || (pkgMode && pkgQuery.trim().length >= 2 && !pkgLoaded) || (filesBusy && query.trim().length >= 3)
    property bool showLoading: false
    onAsyncLoadingChanged: {
        if (asyncLoading) loadDelay.restart();
        else { loadDelay.stop(); showLoading = false; }
    }
    Timer { id: loadDelay; interval: 150; onTriggered: launcher.showLoading = true }
    function loadingRows() { return showLoading ? [{ kind: "loading", name: "" }, { kind: "loading", name: "" }] : []; }
    function noticeRow(title, detail, action) { return { kind: "notice", name: title, sub: detail, actionLabel: action || "" }; }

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
        if (query.startsWith(">")) {
            const n = query.slice(1).trim().toLowerCase();
            // `also`: an old name it still answers to ("vitals" → System).
            const hit = x => !n || x.name.toLowerCase().indexOf(n) >= 0 || x.sub.toLowerCase().indexOf(n) >= 0 || (x.also || "").indexOf(n) >= 0;
            section("Modes", modes.filter(hit).map(m => ({ kind: "mode", name: m.name, sub: m.sub + "  ·  " + m.prefix.trim(), glyph: m.glyph, prefix: m.prefix })));
            section("Run", actions.filter(hit).map(a => ({ kind: "action", action: a, name: a.name, sub: a.sub, glyph: a.glyph })));
            return out;
        }
        if (pkgMode) {
            const n = pkgQuery.trim();
            if (pkgNote) out.push({ kind: "tips", name: "", sub: pkgNote, tips: [] });
            if (n.length < 2) out.push({ kind: "tips", name: "", prefix: "+ ", sub: "Type a package name: Arch's repositories, then the AUR", tips: ["+ firefox", "+ ripgrep", "+ obs"] });
            else if (!pkgLoaded) out.push(...loadingRows());
            else if (!pkgHits.length) out.push({ kind: "tips", name: "", sub: "No package matches “" + n + "”", tips: [] });
            else section("Packages", pkgHits.map(p => ({
                kind: "pkg", pkg: p, name: p.name,
                sub: (armedPkg === p.name ? "↵ again to " + (p.installed ? "remove it" : "install it") + " in a terminal · " : "")
                     + (p.aur ? (p.installed ? "AUR" : "AUR · ↵ reads its build files first") : p.repo) + " · " + p.version + (p.installed ? " · installed" : "") + (p.desc ? " · " + p.desc : ""),
                glyph: p.installed ? "\u{f012c}" : "\u{f03d7}" })));
            return out;
        }
        if (procMode) {
            const n = procQuery.trim();
            if (procNote) out.push({ kind: "tips", name: "", sub: procNote, tips: [] });
            if (portMode) {
                if (Ports.phase === "error") out.push(noticeRow("Can't read listening ports", "The port list isn't available right now.", "Try again"));
                else if (Ports.phase === "loading") out.push(...loadingRows());
                else {
                    const rows = portRows();
                    if (!rows.length) out.push({ kind: "tips", name: "", prefix: "! ", sub: n === ":" ? "Nothing is listening right now" : "Nothing listens on " + n.replace(/^:/, ""), tips: ["! :", "! :3000", "! shop"] });
                    else section(n === ":" ? "Listening ports" : "Listening on " + n.replace(/^:/, ""), rows);
                }
                return out;
            }
            if (procError) out.push(noticeRow("Can't read what's running", "The process list isn't available right now.", "Try again"));
            else if (!procLoaded) out.push(...loadingRows());
            else {
                const rows = n ? portRows().concat(procRows()) : procRows();
                if (!rows.length) out.push({ kind: "tips", name: "", prefix: "! ", sub: n ? "Nothing running or serving matches “" + n + "”" : "Nothing found", tips: ["! zen", "! 3000", "! node"] });
                else section(n ? "Processes and ports" : "Using the most right now", rows);
            }
            return out;
        }
        // `:` emoji, `;` Nerd-font glyphs (HyDE's databases, services/Glyphs).
        if (query.startsWith(":") || query.startsWith(";")) {
            const emo = query.startsWith(":");
            if (emo) Glyphs.wantEmoji = true; else Glyphs.wantGlyphs = true;
            const hits = Glyphs.search(emo ? Glyphs.emoji : Glyphs.glyphs, query.slice(1), 60);
            if (emo ? Glyphs.emojiMissing : Glyphs.glyphsMissing)
                out.push({ kind: "tips", name: "", sub: (emo ? "Emoji" : "Glyphs") + " list isn't installed yet", tips: [] });
            section(emo ? "Emoji" : "Glyphs", hits.map(e => ({ kind: emo ? "emoji" : "glyph", name: e.name, sub: emo ? "Emoji" : "Nerd Font glyph", ch: e.ch, glyph: e.ch })));
            return out;
        }
        if (!q) {
            // What you use most as one row of icons (a dock): icons are found
            // faster than names, and one row leaves the list for actions.
            // ←/→ walk it, ↩ opens, ⌥1…⌥8 open one directly. Fewer than
            // three used apps yet: plain rows.
            const top = apps.map(e => ({ e: e, f: frecency(e.id) })).filter(x => x.f > 0).sort((a, b) => b.f - a.f).slice(0, 8)
                            .map(x => ({ kind: "app", entry: x.e, name: x.e.name, sub: x.e.genericName || x.e.comment || "", icon: x.e.icon }));
            if (top.length >= 3) section("Frequent", [{ kind: "dock", name: "Frequent", items: top }]);
            else section("Frequent", top);
            if (!top.length) section("Applications", configuredApps());
            section("Actions", actions.slice().sort((a, b) => frecency("action:" + b.name) - frecency("action:" + a.name)).slice(0, 4)
                                      .map(a => ({ kind: "action", action: a, name: a.name, sub: a.sub, glyph: a.glyph })));
            // Every app, A to Z, to browse instead of search (scroll or ↓).
            section("All Applications", apps.slice().sort((a, b) => a.name.localeCompare(b.name))
                                            .map(e => ({ kind: "app", entry: e, name: e.name, sub: e.genericName || e.comment || "", icon: e.icon })));
            return out;
        }
        const appsHit = [], winHit = [], actHit = [];
        for (const e of apps) {
            const m = score(q, e.name, [e.genericName, (e.keywords || []).join(" "), e.id]);
            if (m) appsHit.push({ kind: "app", entry: e, name: e.name, pos: m.pos, sub: e.genericName || e.comment || "", icon: e.icon, rank: m.score + Math.min(40, frecency(e.id) * 8) });
        }
        for (const t of Hyprland.toplevels.values) {
            const cls = t.lastIpcObject ? (t.lastIpcObject.class || "") : "";
            const app = cls ? DesktopEntries.heuristicLookup(cls) : null;
            const m = score(q, t.title, [cls, app ? app.name : ""]);
            if (m) winHit.push({ kind: "window", toplevel: t, name: t.title || cls, pos: m.pos, sub: (app ? app.name : cls) + (t.workspace && t.workspace.id > 0 ? " · workspace " + ((t.workspace.id - 1) % 10 + 1) : ""), icon: app ? app.icon : cls.toLowerCase(), rank: m.score * 0.85 });
        }
        for (const a of actions) {
            if (a.need && !launcher.have[a.need]) continue;
            const m = score(q, a.name, [a.sub, a.also || ""]);
            if (m) actHit.push({ kind: "action", action: a, name: a.name, pos: m.pos, sub: a.sub, glyph: a.glyph, rank: m.score * 0.9 + Math.min(20, frecency("action:" + a.name) * 4) });
        }
        // Weak matches go when a strong one exists (fuzzy noise).
        const all = [...appsHit, ...winHit, ...actHit];
        const bestRank = all.reduce((b, r) => Math.max(b, r.rank), 0);
        const keep = r => r.rank >= bestRank * 0.35;
        const by = rows => rows.filter(keep).sort((a, b) => b.rank - a.rank);
        if (calcRow) section("Calculator", [calcRow]);
        if (timerRow) section("Timer", [{ kind: "timer", name: "Start a " + Timers.label(timerRow.secs) + " timer" + (timerRow.name ? " · " + timerRow.name : ""), sub: "In the island, with a ring", glyph: "\u{f13ab}", secs: timerRow.secs, label: timerRow.name }]);
        if (remindRow) section("Reminder", [{ kind: "remind", name: "Remind me " + Reminders.when(remindRow.at) + " · " + remindRow.text, sub: "In the island and as a notification", glyph: "\u{f009a}" }]);
        if (alarmRow) section("Alarm", [{ kind: "alarm", name: "Alarm " + (Dates.dayOffset(alarmRow.at) === 0 ? Dates.time(alarmRow.at) : Dates.weekdayTime(alarmRow.at)) + (alarmRow.label !== "Alarm" ? " · " + alarmRow.label : ""), sub: Alarms.canWake ? "Wakes the laptop if it's asleep" : "Rings when the laptop is awake (Settings → Reminders & Alarms to wake it)", glyph: "\u{f0020}" }]);
        if (noteText) section("Note", [{ kind: "note", name: "Note “" + noteText + "”", sub: "Added to " + Notes.file.replace(Quickshell.env("HOME"), "~"), glyph: "\u{f0219}", text: noteText }]);
        if (pomoRow) section("Focus", [{ kind: "pomo", name: Timers.pomo ? "Stop the pomodoro" : "Start a pomodoro", sub: "25 min work · 5 min break · ×4, then 15", glyph: "\u{f13ab}" }]);
        const top = all.filter(keep).sort((a, b) => b.rank - a.rank)[0];
        if (top) section("Top Hit", [top]);
        section("Applications", by(appsHit).filter(r => r !== top).slice(0, 8));
        section("Windows", by(winHit).filter(r => r !== top).slice(0, 5));
        section("Actions", by(actHit).filter(r => r !== top).slice(0, 4));
        // Settings pages that match ("idle", "screensaver", "24-hour"), like Spotlight.
        if (q.length >= 3) section("Settings", SettingsIndex.search(q).slice(0, 2).map(x => ({ kind: "setting", name: x.label, sub: "Settings", glyph: x.glyph, page: x.id })));
        section("Files", fileHits.length ? fileHits : (filesBusy ? loadingRows() : []));
        // Last: the web, for anything the machine doesn't have.
        if (!calcRow && !timerRow && !remindRow && !alarmRow && !noteText && !pomoRow) section("Web", [{ kind: "web", name: "Search the web for “" + query.trim() + "”", sub: "DuckDuckGo", glyph: "\u{f059f}" }]);
        return out;
    }
    function isRow(r) { return !!r && r.kind !== "header" && r.kind !== "tips" && r.kind !== "loading" && r.kind !== "notice"; }
    // The dock row's chosen tile (←/→ while the dock row is selected).
    property int dockSel: 0
    readonly property var dockRow: results.find(r => r.kind === "dock") || null
    readonly property bool onDock: !!results[current] && results[current].kind === "dock"
    onDockRowChanged: dockSel = 0
    readonly property int selectable: results.filter(r => launcher.isRow(r)).length
    // New results snap: the selection lands on the first real row and the list
    // is back at the top on the same frame. No highlight travels between
    // keystrokes (DESIGN.md: searching snaps, no choreography between keys) —
    // each row draws its own selection, like Spotlight.
    onResultsChanged: {
        // Processes refresh under you: the selection stays on the same process
        // (by pid), never slides to another one you might then end.
        if (procMode && selPid) {
            const at = results.findIndex(r => r.kind === "proc" && r.proc.pid === selPid);
            if (at >= 0) { current = at; return; }
        }
        current = results.findIndex(r => launcher.isRow(r));
        list.positionViewAtBeginning();
    }
    property int selPid: 0
    onCurrentChanged: {
        const r = results[current];
        selPid = procMode && r && r.kind === "proc" ? r.proc.pid : 0;
        if (armedPid && selPid !== armedPid) armedPid = 0;     // moving away disarms
        if (Ports.armedKey && (!r || r.kind !== "port" || r.port.key !== Ports.armedKey)) { Ports.armedKey = ""; Ports.armedAction = ""; }
    }

    function run(r) {
        if (!r || !isRow(r)) return;
        if (r.kind === "ext") {
            if (r.ext.url) { if (Links.safeLink(r.ext.url)) Apps.open(r.ext.url); }
            else if (r.ext.run) Apps.run(r.ext.run);
            Island.close();
            return;
        }
        if (r.kind === "proc") { endProc(r, false); return; }
        if (r.kind === "port") { endPort(r, false); return; }
        if (r.kind === "pkg") { runPkg(r); return; }
        if (r.kind === "emoji" || r.kind === "glyph") {
            // Typed into the window you came from once the island lets go of
            // the keyboard, and left on the clipboard too.
            Quickshell.execDetached(["wl-copy", "--", r.ch]);
            Quickshell.execDetached(["sh", "-c", "sleep 0.18; wtype -- \"$1\"", "sh", r.ch]);
        } else if (r.kind === "mode") {
            field.text = r.prefix;
            field.cursorPosition = field.text.length;
            return;
        } else if (r.kind === "calc") {
            if (r.name === "…") return;
            Quickshell.execDetached(["wl-copy", "--", r.name.replace(/,(?=\d{3})/g, "")]);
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
        } else if (r.kind === "web") {
            Apps.open("https://duckduckgo.com/?q=" + encodeURIComponent(query.trim()));
        } else if (r.kind === "window") {
            Hyprland.dispatch("hl.dsp.focus({window = 'address:0x" + r.toplevel.address + "'})");
        } else if (r.kind === "action") {
            used("action:" + r.name);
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
            out += hit.has(i) ? "<font color=\"" + Theme.accent + "\">" + esc(name[i]) + "</font>" : esc(name[i]);
        return out;
    }
    function move(d) {
        if (!selectable) return;
        let i = current;
        do { i = (i + d + results.length) % results.length; } while (!isRow(results[i]));
        current = i;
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
            color: Theme.textTertiary
        }
        TextInput {
            id: field
            anchors { left: lens.right; leftMargin: 12; right: parent.right; verticalCenter: parent.verticalCenter }
            focus: true
            font.family: Theme.fontText
            font.pixelSize: Theme.sp(Theme.tTitle3)
            font.variableAxes: Theme.axesFor(Theme.sp(Theme.tTitle3))
            color: Theme.textPrimary
            selectionColor: Theme.wash(5)
            selectedTextColor: Theme.textPrimary
            cursorDelegate: Rectangle { width: 2; radius: 1; color: Theme.blue; visible: field.cursorVisible }
            onTextChanged: { launcher.query = text; Island.lastQuery = text; }
            // The last search comes back, selected: typing replaces it, ↵ repeats it.
            Component.onCompleted: {
                if (Island.prefill) { text = Island.prefill; cursorPosition = text.length; Island.prefill = ""; }
                else { text = Island.lastQuery; selectAll(); }
            }
            Keys.onPressed: event => {
                const k = event.key, ctrl = event.modifiers & Qt.ControlModifier;
                const alt = event.modifiers & Qt.AltModifier;
                const shift = event.modifiers & Qt.ShiftModifier;
                if (k === Qt.Key_Escape && field.text !== "") { field.text = ""; event.accepted = true; return; }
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
                if (ctrl && k >= Qt.Key_1 && k <= Qt.Key_6) {
                    const mode = launcher.modePills[k - Qt.Key_1];
                    if (mode) launcher.enterMode(mode.prefix);
                    event.accepted = true;
                    return;
                }
                if (k === Qt.Key_Down || k === Qt.Key_Tab || (ctrl && (k === Qt.Key_J || k === Qt.Key_N))) launcher.move(1);
                else if (k === Qt.Key_Up || k === Qt.Key_Backtab || (ctrl && (k === Qt.Key_K || k === Qt.Key_P))) launcher.move(-1);
                else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && shift && launcher.results[launcher.current] && launcher.results[launcher.current].kind === "port") {
                    launcher.endPort(launcher.results[launcher.current], true);
                    event.accepted = true;
                }
                else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && ctrl && launcher.results[launcher.current] && (launcher.results[launcher.current].kind === "proc" || launcher.results[launcher.current].kind === "port")) {
                    const r = launcher.results[launcher.current];
                    if (r.kind === "port") launcher.endPort(r, true); else launcher.endProc(r, true);
                    event.accepted = true;
                }
                else if (k === Qt.Key_O && ctrl && launcher.results[launcher.current] && launcher.results[launcher.current].kind === "port") {
                    const r = launcher.results[launcher.current];
                    if (r.port.openable) Ports.openUrl(r.port.port, r.port.host);
                    event.accepted = true;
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
            Label {
                visible: !field.text
                anchors.verticalCenter: parent.verticalCenter
                // The hints go first when it can't hold them (200 % Text size).
                text: Theme.textScale >= 1.5 ? "Search apps, windows, actions" : "Search apps, windows, actions    = math   > modes"
                size: Theme.tTitle3
                color: Theme.textTertiary
            }
        }
    }
    Rectangle { x: 0; y: 63; width: parent.width; height: 1; color: Theme.wash(2) }

    // ── Results ──────────────────────────────────────────────────────────
    ListView {
        id: list
        x: 8; y: 64
        width: parent.width - 16
        height: launcher.maxRows * launcher.rowH
        clip: true
        model: launcher.results
        boundsBehavior: Flickable.StopAtBounds
        currentIndex: -1
        highlightFollowsCurrentItem: false
        property Item selRow: null
        FluidHighlight {
            parent: list.contentItem
            target: list.selRow && list.selRow.lit ? list.selRow : null
            instant: !launcher.pointerPicked
            inset: 2
            fill: Theme.wash(2)
            edge: Theme.edge(0)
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
            readonly property bool notice: modelData.kind === "notice"
            readonly property bool loading: modelData.kind === "loading"
            readonly property bool dock: modelData.kind === "dock"
            width: list.width
            height: notice ? Theme.sp(78) : loading ? launcher.rowH : tips ? Theme.sp(84) : header ? Theme.sp(30) : card ? Theme.sp(78) : dock ? 100 : launcher.rowH

            // No cascade: the launcher opens many times a day and the island's
            // grow already carries it in (one entrance per container).

            readonly property bool lit: on && !header && !dock && !notice && !loading
            onLitChanged: if (lit) list.selRow = row
            Component.onCompleted: if (lit) list.selRow = row

            Label {
                visible: row.header && !row.tips
                x: 14; anchors.bottom: parent.bottom; anchors.bottomMargin: 6
                text: row.modelData.name
                size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.textTertiary
                extraTracking: 0.4
            }

            Notice {
                visible: row.notice
                anchors { left: parent.left; right: parent.right; leftMargin: 10; rightMargin: 10; verticalCenter: parent.verticalCenter }
                glyph: "\u{f0026}"
                title: row.modelData.name || ""
                detail: row.modelData.sub || ""
                action: row.modelData.actionLabel || ""
                onActed: if (launcher.portMode) Ports.retry(); else if (launcher.procMode) procSoon.restart()
            }
            Row {
                visible: row.loading
                anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                spacing: 12
                Skeleton { anchors.verticalCenter: parent.verticalCenter; width: Theme.rowMark; height: width; radius: Theme.r1 }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.s1 + 2
                    Skeleton { width: Theme.sp(170); height: Theme.sp(12) }
                    Skeleton { width: Theme.sp(110); height: Theme.sp(10) }
                }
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
                            width: tipText.implicitWidth + 16; height: 24; radius: Theme.r2
                            color: tipArea.containsMouse ? Theme.pillHover : Theme.pill
                            Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                            Label { id: tipText; anchors.centerIn: parent; text: parent.modelData; size: Theme.tSub; color: Theme.textSecondary; tabular: true }
                            MouseArea {
                                id: tipArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { field.text = (row.modelData.prefix !== undefined ? row.modelData.prefix : "= ") + parent.modelData.replace(/^[+!=:;>]+\s*/, "").replace("×", "*"); field.cursorPosition = field.text.length; field.forceActiveFocus(); }
                            }
                            Accessible.role: Accessible.Button
                            Accessible.name: "Try " + modelData
                            Accessible.onPressAction: { field.text = (row.modelData.prefix !== undefined ? row.modelData.prefix : "= ") + modelData.replace(/^[+!=:;>]+\s*/, "").replace("×", "*"); field.cursorPosition = field.text.length; field.forceActiveFocus(); }
                        }
                    }
                }
                Label { visible: text !== ""; width: parent.width; elide: Text.ElideRight; text: row.modelData.sub || ""; size: Theme.tFootnote; color: Theme.textTertiary }
            }

            // The shared row (components/ListRow): its icon, the name with the
            // letters you typed in the accent, what it is, and on the chosen
            // row what ↵ does (room for that hint only on that row).
            ListRow {
                visible: !row.header && !row.card && !row.dock && !row.notice && !row.loading
                width: parent.width
                minHeight: launcher.rowH
                lead: Item {
                    id: iconBox
                    anchors.fill: parent
                    readonly property string path: row.modelData.icon ? NotifAdapters.iconSource(row.modelData.icon) : ""
                    IconImage { anchors.fill: parent; visible: iconBox.path !== ""; source: iconBox.path; asynchronous: true }
                    Rectangle {
                        visible: iconBox.path === ""
                        anchors.fill: parent; radius: 9
                        color: Theme.pill
                        Text {
                            textFormat: Text.PlainText
                            anchors.centerIn: parent
                            text: row.modelData.glyph || "\u{f0b2a}"
                            font.family: row.modelData.kind === "port" ? Theme.compactFamily(Theme.wBold) : row.modelData.kind === "calc" ? Theme.roundedFamily(Theme.wRegular) : row.modelData.kind === "emoji" ? "Noto Color Emoji" : Theme.fontGlyph
                            font.pixelSize: row.modelData.kind === "port" ? Theme.sp(Theme.tCaption) : row.modelData.kind === "calc" ? 18 : row.modelData.kind === "emoji" ? 22 : 17
                            font.weight: row.modelData.kind === "port" ? Theme.wBold : Theme.wRegular
                            color: row.modelData.kind === "port" ? Theme.textPrimary : Theme.textSecondary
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
                trailOpacity: row.on && Theme.textScale < 1.5 ? 1 : 0
                trail: Row {
                    id: hint
                    spacing: 8
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: row.modelData.kind === "proc" ? (row.modelData.armed ? (launcher.armedForce ? "Force quit" : "End") : row.modelData.proc.mine ? "End…" : "")
                            : row.modelData.kind === "port" ? (row.modelData.armed ? "Stop :" + row.modelData.port.port : "Stop")
                            : row.modelData.kind === "pkg" ? (row.modelData.pkg.installed ? "Remove" : "Install") : launcher.verbs[row.modelData.kind] || ""
                        size: Theme.tSub
                        color: Theme.textSecondary
                    }
                    KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "↵" }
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
                            color: Theme.wash(2)
                            border.width: 1
                            border.color: Theme.edge(0)
                            opacity: tile.chosen ? 1 : tileArea.containsMouse ? 0.6 : 0     // instant, like the rows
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
                            onPositionChanged: mouse => {
                                const g = mapToGlobal(mouse.x, mouse.y);
                                const was = launcher.lastPointer;
                                launcher.lastPointer = g;
                                if (was && (g.x !== was.x || g.y !== was.y)) { launcher.current = row.index; launcher.dockSel = tile.index; }
                            }
                            onClicked: launcher.run(tile.modelData)
                        }
                        Accessible.selected: tile.chosen
                        Accessible.onPressAction: launcher.run(tile.modelData)
                    }
                }
            }
            MouseArea {
                anchors.fill: parent
                enabled: !row.header && !row.dock && !row.notice && !row.loading
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                // Only a pointer that moves picks: one resting where the list
                // opens must not steal the selection from the keyboard.
                // (Qt also reports a "move" when rows appear under a still
                // pointer: compare screen positions.)
                onPositionChanged: mouse => {
                    const g = mapToGlobal(mouse.x, mouse.y);
                    const was = launcher.lastPointer;
                    launcher.lastPointer = g;
                    if (was && (g.x !== was.x || g.y !== was.y) && launcher.current !== row.index) {
                        launcher.pointerPicked = true;
                        launcher.current = row.index;
                        launcher.pointerPicked = false;
                    }
                }
                onEntered: if (row.modelData.kind === "port") launcher.hoverPort = true
                onExited: if (row.modelData.kind === "port") launcher.hoverPort = false
                onClicked: launcher.run(row.modelData)
            }
            // Right-click: what the keys do, for the pointer too (⌃↵ force
            // quit, a file's folder and path). Ending asks twice either way.
            ContextMenu {
                id: rowMenu
                target: row
                bounds: launcher
                enabled: !row.header && !row.dock && !row.tips && !row.notice && !row.loading
                title: row.modelData.name || ""
                readonly property bool proc: row.modelData.kind === "proc"
                readonly property bool file: row.modelData.kind === "file"
                readonly property bool armed: proc && launcher.armedPid === (row.modelData.proc || {}).pid
                ContextMenuItem {
                    text: rowMenu.proc ? (rowMenu.armed && !launcher.armedForce ? "End — again to confirm" : "End")
                        : row.modelData.kind === "pkg" ? (row.modelData.pkg.installed ? "Remove" : "Install") : launcher.verbs[row.modelData.kind] || "Open"
                    glyph: rowMenu.proc ? "\u{f0156}" : "\u{f03cc}"
                    shortcut: "↵"
                    onTriggered: launcher.run(row.modelData)
                }
                ContextMenuItem {
                    visible: rowMenu.proc
                    text: rowMenu.armed && launcher.armedForce ? "Force quit — again to confirm" : "Force quit"
                    glyph: "\u{f0a7a}"
                    shortcut: "Ctrl+↵"
                    variant: "destructive"
                    onTriggered: launcher.endProc(row.modelData, true)
                }
                ContextMenuItem { visible: rowMenu.file; text: "Open enclosing folder"; glyph: "\u{f024b}"; shortcut: "Ctrl+↵"; onTriggered: launcher.fileFolder(row.modelData) }
                // The rehearsal stages a row's menu: menuAt (-2: the first result that has one).
                Component.onCompleted: {
                    const at = launcher.menuAt === -2 ? launcher.results.findIndex(r => ["header", "tips", "dock"].indexOf(r.kind) < 0) : launcher.menuAt;
                    if (at >= 0 && at === row.index && rowMenu.enabled) Qt.callLater(() => rowMenu.popup(row.width * 0.55, row.height / 2));
                }
                ContextMenuItem { visible: rowMenu.file; text: "Copy path"; glyph: "\u{f018f}"; shortcut: "Alt+↵"; onTriggered: launcher.copyPath(row.modelData) }
            }
            // A result as a screen reader reads it (the dock's tiles name themselves).
            Accessible.role: row.header || row.dock ? Accessible.Grouping : Accessible.ListItem
            Accessible.name: row.modelData.kind === "header" ? (row.modelData.name || "") : row.tips ? "Try" : row.dock ? "Apps" : (row.modelData.name || "")
            Accessible.description: row.header || row.dock ? "" : (row.modelData.sub || row.modelData.note || "")
            Accessible.selected: row.on && !row.header && !row.dock
            Accessible.onPressAction: if (!row.header && !row.dock) launcher.run(row.modelData)
        }

        Label {
            visible: launcher.selectable === 0 && launcher.query.trim() !== "" && !launcher.calcMode
            anchors.centerIn: parent
            text: "No match for “" + launcher.query.trim() + "”"
            size: Theme.tBody
            color: Theme.textTertiary
        }
    }
    ScrollFade { flickable: list }
    ScrollHint { flickable: list; inside: true }

    // ── Footer ───────────────────────────────────────────────────────────
    Rectangle { x: 0; y: parent.height - launcher.footH; width: parent.width; height: 1; color: Theme.wash(1) }
    Row {
        anchors { left: parent.left; leftMargin: 20; bottom: parent.bottom; bottomMargin: 14 }
        spacing: 16
        Repeater {
            model: Theme.textScale >= 1.5
                ? [["↵", launcher.enterVerb(launcher.results[launcher.current])], ["esc", "Close"]]
                : launcher.results[launcher.current] && launcher.results[launcher.current].kind === "file"
                ? [["↵", "Open"], ["Ctrl+↵", "Folder"], ["Alt+↵", "Copy path"], ["esc", "Close"]]
                : launcher.onDock ? [["←→", "App"], ["↵", "Open"], ["Alt+1–8", "Open one"], ["esc", "Close"]]
                : [["↑↓", "Choose"], ["↵", launcher.enterVerb(launcher.results[launcher.current])], ["esc", "Close"]]
            Row {
                required property var modelData
                spacing: 6
                KeyCap { anchors.verticalCenter: parent.verticalCenter; text: parent.modelData[0] }
                Label { anchors.verticalCenter: parent.verticalCenter; text: parent.modelData[1]; size: Theme.tFootnote; color: Theme.textTertiary }
            }
        }
    }
    Row {
        anchors { right: parent.right; rightMargin: Theme.s4; bottom: parent.bottom; bottomMargin: Theme.s3 }
        spacing: Theme.s2
        Repeater {
            model: launcher.query === "" ? launcher.modePills : []
            Rectangle {
                required property var modelData
                required property int index
                readonly property var mode: modelData
                readonly property int modeIndex: index
                width: Theme.rowMark; height: width
                radius: Theme.r1
                color: modeArea.containsMouse ? Theme.pillHover : Theme.pill
                Label { anchors.centerIn: parent; text: parent.mode.mark; size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.textSecondary }
                MouseArea {
                    id: modeArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { launcher.enterMode(parent.mode.prefix); field.forceActiveFocus(); }
                }
                Tip { text: parent.mode.label + " · Ctrl+" + (parent.modeIndex + 1); shown: modeArea.containsMouse }
                Accessible.role: Accessible.Button
                Accessible.name: mode.label + " mode"
                Accessible.onPressAction: launcher.enterMode(mode.prefix)
            }
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            text: launcher.query && Theme.textScale < 1.5 ? launcher.selectable + (launcher.selectable === 1 ? " result" : " results") : ""
            size: Theme.tSub
            color: Theme.textTertiary
        }
    }
}
