pragma Singleton

// What the island is showing beyond the bar: one panel at a time ("" when
// none), on one screen. Panels grow out of the island (docs/ISLAND.md):
// calendar from the clock, the power menu (Super+Backspace), the launcher (Super+A),
// settings (Super+Ctrl+I).
//
//   Island.toggle("calendar", "DP-3")     qs ipc call island toggle power
//
// Opening needs no island bar: with Waybar still in charge the island is
// hidden at rest and only appears, under Waybar, to hold the panel.
// (No braces before the pragma: Quickshell's scanner stops at the first.)

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.config
import "authWords.mjs" as AuthWords
import "layers.mjs" as Layers
import "dropShelf.mjs" as DropShelfLogic
import "calcTape.mjs" as CalcTape
import "panelCounts.mjs" as PanelCounts
import "newWindow.mjs" as NewWindow
import "panelToggle.mjs" as PanelToggle
import "stacking.mjs" as Stacking
import "fullscreenState.mjs" as FilmState
import "sections.mjs" as Sections

Singleton {
    id: root

    // Every panel the island opens, by name, with what it is called: the one
    // list (its name for a screen reader, the Back row's "‹ Calendar").
    // IslandBar maps each name to its component (tests/shell/island-panels.test.mjs).
    readonly property var titles: ({ calendar: "Calendar", power: "Power", launcher: "Search", settings: "Settings", system: "System", theme: "Themes", keys: "Shortcuts", switcher: "Windows", live: "Live", updates: "Software Update", media: "Now Playing", timer: "Timer", agents: "Agents", usage: "Usage", read: "Read", cleanup: "Cleanup", notifications: "Notifications", controls: "Controls", welcome: "Welcome", meeting: "Meeting", dictation: "Dictation", commands: "Voice commands", kura: "Files", desktops: "Agent desktops", buckets: "Buckets" })
    readonly property var panels: Object.keys(titles)
    function titleOf(name) { return titles[name] || ""; }
    // Old names that still open their panel: "vitals" (machine + agents'
    // usage side by side) became the System section, usage its own section.
    // Anything that still says vitals (a bind, a script, `kuwai vitals`) works.
    readonly property var aliases: ({ vitals: "system", t3: "agents", files: "kura", shiori: "kura" })
    function canon(name) { return aliases[name] || name; }
    property string panel: ""
    property int keySeq: 0
    function noteKey() { keySeq++; }
    // Each screen's island width at rest, so other surfaces (the clipboard,
    // toasts) can grow out of exactly its shape. Set by IslandBar.
    property var restWidths: ({})
    function setRestWidth(screenName, w) {
        if (!screenName || restWidths[screenName] === w) return;
        const m = Object.assign({}, restWidths);
        m[screenName] = w;
        restWidths = m;
    }
    // The island's resting shape per screen, published for kuwai's password
    // prompt (shell-auth/, its own process) so it can grow out of exactly this
    // shape: $XDG_RUNTIME_DIR/kuwai/island.json (tmpfs, this user only).
    property var restShapes: ({})
    property var reaches: ({})
    function setReach(screenName, y) {
        if (!screenName || reaches[screenName] === y) return;
        const m = Object.assign({}, reaches);
        m[screenName] = y;
        reaches = m;
    }
    property var voxDrawn: ({})
    function setVoxDrawn(who, screenName, on) { voxDrawn = Stacking.drawnWith(voxDrawn, who, screenName, on); }
    property var filmHoles: ({})
    function setFilmHole(screenName, r) {
        if (!screenName) return;
        const was = filmHoles[screenName] || null;
        if (was === r || (was && r && was.x === r.x && was.y === r.y && was.w === r.w && was.h === r.h)) return;
        const m = Object.assign({}, filmHoles);
        if (r) m[screenName] = r;
        else delete m[screenName];
        filmHoles = m;
    }
    property var shelves: ({})
    property var dragStage: null
    function setShelf(screenName, up) { shelves = Stacking.drawnWith(shelves, screenName, screenName, up); }
    property var shelfFiles: []
    property var shelfStage: null
    property string shelfOpenOn: ""
    signal shelfShow(string screenName)
    signal phoneShow(string screenName, string mode)
    signal phoneFile(string screenName, string path)
    readonly property string shelfHelper: Paths.root + "/lib/kuwai_shelf.py"
    readonly property string shelfPath: Paths.stateHome + "/kuwai/drop-shelf.json"
    property bool shelfLoaded: false
    property bool shelfPending: false
    property bool shelfReset: false
    property var shelfRemoved: []
    function shelfKeep(paths) { shelfFiles = DropShelfLogic.keep(shelfFiles, paths); saveShelf(); }
    function shelfRemove(path) {
        if (!shelfLoaded) shelfRemoved = shelfRemoved.concat([path]);
        shelfFiles = shelfFiles.filter(p => p !== path);
        saveShelf();
    }
    function shelfClear() { shelfReset = true; shelfFiles = []; saveShelf(); }
    function saveShelf() {
        shelfPending = !shelfLoaded || shelfWriter.running;
        if (!shelfPending) shelfWriter.running = true;
    }
    property bool shelfMissing: false
    function refreshShelf() {
        if (!shelfLoaded || shelfWriter.running) return;
        shelfReader.previous = shelfFiles;
        shelfLoaded = false;
        shelfReader.running = true;
    }
    Timer {
        interval: Theme.panelForgetMs
        running: root.shelfMissing && root.shelfLoaded && !shelfWriter.running
        onTriggered: root.refreshShelf()
    }
    Process {
        id: shelfReader
        property var previous: []
        command: ["python3", root.shelfHelper, "status", root.shelfPath]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                let state;
                try { state = JSON.parse(text); } catch (e) { state = null; }
                if (state && !root.shelfReset) {
                    const restored = state.paths.filter(p => !root.shelfRemoved.includes(p));
                    const added = root.shelfFiles.filter(p => !shelfReader.previous.includes(p) || root.shelfRemoved.includes(p));
                    root.shelfFiles = DropShelfLogic.keep(restored, added);
                    root.shelfMissing = state.missing;
                }
                shelfReader.previous = [];
                root.shelfRemoved = [];
                root.shelfLoaded = true;
                if (root.shelfPending) root.saveShelf();
            }
        }
    }
    Process {
        id: shelfWriter
        command: ["python3", root.shelfHelper, "save", root.shelfPath]
        stdout: StdioCollector { onStreamFinished: if (text.trim()) root.shelfMissing = text.trim() === "true" }
        onStarted: {
            write(JSON.stringify({ paths: root.shelfFiles, clear: root.shelfReset }));
            root.shelfReset = false;
            stdinEnabled = false;
        }
        onExited: code => {
            stdinEnabled = true;
            if (root.shelfPending) root.saveShelf();
            else if (code !== 0) Moments.failed({ label: "Couldn’t save kept files", still: "They stay here until you log out", icon: "files", act: ["Try again", () => root.saveShelf()] });
        }
        stdinEnabled: true
    }
    function stageShelf(stage) { shelfStage = Object.assign({ screen: "", mode: "keep", paths: [], text: "", note: "" }, stage || {}); }
    function filmWs(ws) { return FilmState.workspaceHasTrueFullscreen(ws, Hyprland.toplevels.values); }
    function filmOn(screen) {
        const m = screen ? Hyprland.monitorFor(screen) : null;
        return !!m && filmWs(m.activeWorkspace);
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "fullscreen" || event.name === "openwindow") { filmLook.always = true; filmLook.restart(); }
            else if (event.name === "movewindowv2" || event.name === "workspacev2" || event.name === "activespecialv2") filmLook.restart();
            else if (event.name === "openlayer" && event.data === "kuwai-auth") root.watchAuth();
        }
    }
    Timer {
        id: filmLook
        property bool always: false
        interval: 40
        onTriggered: {
            if (always || Hyprland.monitors.values.some(m => !!m.activeWorkspace && m.activeWorkspace.hasFullscreen)) Hyprland.refreshToplevels();
            always = false;
        }
    }
    function voxLayer(screen) { return Stacking.voxLayer(filmOn(screen)) === "overlay" ? WlrLayer.Overlay : WlrLayer.Top; }
    property var spreadOn: ({})
    readonly property bool spread: Object.keys(spreadOn).some(s => Screens.present(s))
    function setSpread(screenName, on) {
        if (!screenName || !!spreadOn[screenName] === on) return;
        const m = Object.assign({}, spreadOn);
        if (on) m[screenName] = true; else delete m[screenName];
        spreadOn = m;
    }
    function setRestShape(screenName, w, h, top, notch) {
        if (!screenName) return;
        const cur = restShapes[screenName];
        if (cur && cur.w === w && cur.h === h && cur.top === top && cur.notch === notch) return;
        const m = Object.assign({}, restShapes);
        m[screenName] = { w: w, h: h, top: top, notch: notch };
        restShapes = m;
        publish.restart();
    }
    Connections {
        target: Saver
        function onBlankedOutputsChanged() { root.publishShape(); }
    }
    function publishShape() {
        shapeFile.setText(JSON.stringify({ screens: restShapes, blanked: Object.keys(Saver.blankedOutputs) }));
    }
    Timer {
        id: publish
        interval: 400
        onTriggered: root.publishShape()
    }
    FileView {
        id: shapeFile
        path: Paths.runtime + "/kuwai/island.json"
        printErrors: false
        atomicWrites: true
    }
    // kuwai's workspace model (features.lua `desktops`): "desktops" (every
    // screen switches together; one row of pills everywhere), "per_screen",
    // or "global". Read from kuwai's state file.
    readonly property string workspaceModel: SessionState.values.workspace_model || "per_screen"
    readonly property var wsBases: {
        const bases = {};
        for (const [name, value] of Object.entries(SessionState.values)) {
            if (name.startsWith("wsbase.") && /^\d+$/.test(value)) bases[name.slice(7)] = Number(value);
        }
        return bases;
    }
    readonly property bool desktops: workspaceModel === "desktops"

    // A password prompt is waiting (kuwai's polkit agent, shell-auth, serves
    // status over a 0600 SO_PEERCRED Unix socket via kuwai-auth-ctl; nothing
    // typed ever comes here). Click brings the prompt to that screen.
    readonly property string authPending: authLive ? AuthWords.believed(authWant, authCmd, authCgroup, Paths.root + "/shell-auth") : ""
    property string authScreen: ""
    property bool authTucked: false
    property bool authAgain: false
    function watchAuth() {
        authAgain = authWatcher.running;
        authWatcher.running = true;
    }
    Process {
        id: authWatcher
        running: true
        command: ["setpriv", "--pdeathsig", "TERM", "--", Paths.bin + "/kuwai-auth-ctl", "watch", "--while-asked"]
        onExited: {
            root.authWant = "";
            root.authAlive = false;
            if (root.authAgain) { root.authAgain = false; Qt.callLater(() => { authWatcher.running = true; }); }
        }
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => {
                let d;
                try { d = JSON.parse(line); } catch (e) { return; }
                if (!d || typeof d !== "object") return;
                root.authWant = String(d.pending || "").trim();
                root.authScreen = String(d.screen || "").trim();
                root.authPid = String(d.pid || "").trim();
                root.authTucked = String(d.state || "").trim() === "tucked";
                if (root.authWant && /^[0-9]+$/.test(root.authPid)) procFile.reload();
                else if (!root.authWant) root.authAlive = false;
            }
        }
    }
    // Only believe it while that prompt process is alive (a crash mid-request
    // must not leave a lock in the island for good).
    property string authWant: ""
    property string authPid: ""
    property bool authAlive: false
    FileView {
        id: procFile
        path: /^[0-9]+$/.test(root.authPid) ? "/proc/" + root.authPid + "/cmdline" : ""
        printErrors: false
        onLoaded: { root.authCmd = text(); cgroupFile.reload(); }
        onLoadFailed: { root.authCmd = ""; root.authAlive = false; }
    }
    FileView {
        id: cgroupFile
        path: /^[0-9]+$/.test(root.authPid) ? "/proc/" + root.authPid + "/cgroup" : ""
        printErrors: false
        onLoaded: { root.authCgroup = text(); root.authAlive = AuthWords.isPrompt(root.authCmd, root.authCgroup, Paths.root + "/shell-auth"); }
        onLoadFailed: { root.authCgroup = ""; root.authAlive = false; }
    }
    property string authCmd: ""
    property string authCgroup: ""
    Timer { interval: 4000; repeat: true; running: root.authWant !== ""; onTriggered: procFile.reload() }
    readonly property bool authLive: authWant !== "" && authAlive
    readonly property bool authShowing: authLive && !authTucked
    function summonAuth(screenName) {
        const s = String(screenName || "").trim();
        if (!/^[A-Za-z0-9._-]{1,64}$/.test(s)) return;
        Quickshell.execDetached([Paths.bin + "/kuwai-auth-ctl", "summon", s]);
    }
    // Minimal island: reveal the resting details for a moment (Super+Alt+I, or
    // the pointer nearing the top edge by the island).
    // Super+Alt+I: on the screen you're looking at, the island opens its
    // expanded view (as if hovered) and, if it's minimal or showing a live
    // activity, its details too. Again while open: it closes.
    property bool peek: false
    property string peekScreen: ""
    property bool peekKeys: false
    // Super+Ctrl+↵: the keyboard on the card the island shows (a notification's
    // peek, an alarm, a reminder, a timer done), which never takes it by
    // itself (typing would land in it). Tab or ←→ between its buttons, ↵
    // presses, Esc gives the keyboard back; off once the card goes.
    property bool cardKeys: false
    property string cardHost: ""
    readonly property var visibleCards: [Alerts.showing ? Alerts.bannerOn : "", Notifs.peekShowing ? Notifs.peekOn : "",
        Moments.card && !Moments.cardObscured ? Moments.cardOn : ""].filter(n => !!n)
    onCardKeysChanged: cardHost = cardKeys ? (visibleCards.includes(Screens.focusedName) ? Screens.focusedName : visibleCards[0] || "") : ""
    onVisibleCardsChanged: if (cardKeys && !visibleCards.includes(cardHost)) cardKeys = false
    property bool notchMenu: false
    property string notchMenuScreen: ""
    property bool rehearseReminder: false
    property string rehearseHover: ""
    property var rehearseHiddenMarks: []
    function openNotchMenu(screenName) {
        closePeek();
        if (panel !== "") close();
        notchMenuScreen = screenName || Screens.focusedName;
        notchMenu = true;
    }
    function closeNotchMenu() {
        notchMenu = false;
        notchMenuScreen = "";
    }
    property string powerChoice: ""
    function requestRestart() { requestPower("reboot"); }
    function requestPower(choice) {
        if (Saver.locked || authShowing || Goodbye.kind || panel === "power") return;
        powerChoice = choice;
        openOn("power", panel ? screen : Screens.focusedName, "key");
    }
    function lock() {
        closePeek();
        closeNotchMenu();
        close();
        if (Quickshell.env("KUWAI_DRYRUN") === "1") return;
        lockDelay.restart();
    }
    Timer { id: lockDelay; interval: 220; onTriggered: Quickshell.execDetached([Paths.bin + "/kuwai", "lock"]) }
    Connections {
        target: Saver
        function onLockedChanged() { if (Saver.locked) root.putAway(); }
        function onShowingChanged() { if (Saver.showing) { root.closePeek(); root.closeNotchMenu(); } }
    }
    signal cleared()
    property var lockedFrom: ({})
    function putAway() {
        const from = {};
        for (const s in restShapes) from[s] = { w: restWidths[s] || restShapes[s].w, h: Math.max(0, (reaches[s] || 0) - restShapes[s].top) };
        lockedFrom = from;
        closePeek();
        closeNotchMenu();
        if (Notifs.centerOpen) Notifs.setCenter(false, "key");
        Clipboard.open = false;
        Clipboard.recordSetup = false;
        if (Notes.shown) Notes.hide();
        if (Assistant.open) Assistant.hide();
        close();
        dismissed();
        cleared();
    }
    function toggleNotchMenu(screenName) {
        const scr = screenName || Screens.focusedName;
        if (notchMenu && (notchMenuScreen === "" || notchMenuScreen === scr)) closeNotchMenu();
        else openNotchMenu(scr);
    }
    function closePeek() {
        peek = false;
        peekKeys = false;
        peekScreen = "";
        peekTimer.stop();
    }
    function togglePeekKeys() {
        if (peek && peekKeys) { closePeek(); return; }
        if (Saver.sessionAway || authShowing) return;
        closeNotchMenu();
        if (panel !== "") close();
        peekTimer.stop();
        Screens.refresh(n => {
            if (Saver.locked) return;
            root.peekScreen = n || Screens.focusedName;
            root.peekKeys = true;
            root.peek = true;
        });
    }
    function peekFor(ms) {
        if (peek) { closePeek(); return; }
        Screens.underPointer(looking => {
            if (Saver.locked) return;
            root.peekScreen = Screens.place(looking);
            root.peekKeys = false;
            root.peek = true;
            peekTimer.interval = ms || 4000;
            peekTimer.restart();
        });
    }
    Timer { id: peekTimer; onTriggered: root.closePeek() }
    property string screen: ""
    // "key" opens without the grow (Emil: never animate what a key does
    // a hundred times a day); "pointer" grows out of the island.
    property string via: "pointer"

    // Panels opened from another panel remember where they came from: a
    // back chevron (or a right click, or the mouse's back button) returns.
    property var history: []
    // A panel with its own levels (Updates → a package's review) takes the
    // one Back row: it sets innerBack to a function and innerBackLabel to where
    // it leads, so there is never a second back button inside the panel.
    property var innerBack: null
    property string innerBackLabel: ""
    property var layers: []
    function pushLayer(id, label, onBack, strip) { layers = Layers.push(layers, id, label, onBack, strip); }
    function popLayer(id) { const next = Layers.pop(layers, id); if (next !== layers) layers = next; }
    readonly property bool inner: Layers.shown(layers) || innerBack !== null
    readonly property string backLabel: Layers.stripLabel(layers) || innerBackLabel
    readonly property bool canBack: history.length > 0 || inner
    function room(inStrip) { return Theme.panelMaxH - (inStrip ? Theme.sp(34) : 0); }

    // `from` "island": opened from the island itself (its clock, rings…);
    // going back returns to it, expanded while the pointer is still there.
    readonly property bool hostsCenter: Settings.bar === "island"
    function isCenter(name) { return name === "notifications" || name === "controls"; }
    function open(name, screenName, how, from) {
        closeNotchMenu();
        if (name === "notifs" || name === "notifications") { Notifs.toggleCenter("notifications", how || "key", screenName || ""); return; }
        if (name === "controls" || name === "sound") { Notifs.toggleCenter(name, how || "key", screenName || ""); return; }
        name = cleanupRoute(name);
        if (name === "bluetooth") { Notifs.openControls("bluetooth", how || "key", screenName || ""); return; }
        name = canon(name);
        if (panels.indexOf(name) < 0) return;
        // From a key (no screen given): ask Hyprland where you are first.
        if (!screenName) { Screens.refresh(n => root.openOn(name, n, how, from)); return; }
        openOn(name, screenName, how, from);
    }
    property string cleanupView: ""
    readonly property var cleanupViews: ({ sweep: "projects", caches: "caches" })
    function cleanupRoute(name) {
        if (!Object.prototype.hasOwnProperty.call(cleanupViews, name)) return name;
        cleanupView = cleanupViews[name];
        return "cleanup";
    }
    property var places: ({})
    function toWindow(name, preview, force) {
        const place = places[name];
        if (!place) return false;
        if (!place.window && !force && (preview || panel === name || !place.preferred)) return false;
        if (!preview) place.detach();
        return true;
    }
    function openOn(name, screenName, how, from, asPreview, docking) {
        if (Saver.locked) return;
        if (name !== "power") powerChoice = "";
        closePeek();
        closeNotchMenu();
        name = cleanupRoute(name);
        name = canon(name);
        if (Notifs.centerOpen && !hostsCenter) Notifs.setCenter(false, how === "key" ? "key" : "pointer");
        if (!docking && toWindow(name, asPreview, false)) return;
        previewing = !!asPreview;
        const s = Screens.place(screenName);
        history = name === "live" ? [] : Sections.historyAfter({ history: history, panel: panel, name: name, sameScreen: s === screen, from: from, hostsCenter: hostsCenter });
        screen = s;
        via = how === "key" ? "key" : "pointer";
        if (panel !== name) layers = [];
        if (panel !== name) countOpen(name);
        panel = name;
    }
    // Sections: panels that are views of one thing (what wants you; what the
    // machine is doing) switch in place, like Clove's tabs: no Back step.
    function sectionsOf(name) { return Sections.sectionsOf(name, hostsCenter); }
    function stepSection(from, by) {
        const to = Sections.step(sectionsOf(from), from, by);
        if (!to) return;
        via = "key";
        switchTo(to);
    }
    function switchTo(name) {
        name = canon(name);
        if (!panel || panel === name || panels.indexOf(name) < 0) return;
        layers = [];
        if (toWindow(name, false, false)) return;
        panel = name;                 // same screen, same history
    }
    function back() {
        const layer = Layers.top(layers);
        if (layer) {
            const keep = layer.back ? layer.back() === true : false;
            if (!keep) popLayer(layer.id);
            return;
        }
        if (innerBack) { innerBack(); return; }
        if (!history.length) { close(); return; }
        const h = history.slice();
        const to = h.pop();
        if (to === "island") { close(); return; }
        layers = [];
        if (root.places?.[to]?.window) { root.places[to].detach(); return; }
        panel = to;
        history = h;
    }
    // Same for the island's panels (not the switcher: it decides on Alt-up).
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "openwindow") return;
            if (root.notchMenu && !root.panel) {
                const to = root.yieldsTo(event.data);
                if (to) { root.closeNotchMenu(); root.giveFocus(to); }
                return;
            }
            if (root.peekKeys && !root.panel && !root.notchMenu) {
                const to = root.yieldsTo(event.data);
                if (to) { root.closePeek(); root.giveFocus(to); }
                return;
            }
            if (!root.panel || root.panel === "switcher") return;
            const addr = root.windowToFollow(event.data, root.keyless);
            if (!addr) return;
            root.close();
            // Give the new window the keyboard (the panel held it): Super+Q
            // and typing then go to the window you're looking at.
            root.giveFocus(addr);
        }
    }
    function shownWorkspaces() {
        const names = [];
        for (const m of Hyprland.monitors.values) {
            if (m.activeWorkspace) names.push(m.activeWorkspace.name);
            const special = m.lastIpcObject && m.lastIpcObject.specialWorkspace;
            if (special && special.name) names.push(special.name);
        }
        return names;
    }
    function yieldsTo(data) { return NewWindow.takesKeyboard(data, shownWorkspaces()); }
    function windowToFollow(data, keyless) {
        const launched = Date.now() - Math.max(Apps.lastLaunchAt, Apps.lastUserLaunchAt) <= 5000;
        return NewWindow.follows(data, shownWorkspaces(), launched, keyless);
    }
    signal dismissed()
    // Give a window that just opened the keyboard, once the surface that held
    // it has let go (the island, the clipboard, the assistant).
    function giveFocus(addr) {
        if (!/^[0-9a-f]+$/i.test(String(addr || ""))) return;
        focusNew.addr = addr;
        focusNew.restart();
    }
    readonly property var keeps: ["screen", "via", "powerChoice", "history", "layers", "innerBack", "innerBackLabel", "previewing", "panel"]
    function kept() { const o = {}; for (const k of keeps) o[k] = root[k]; return o; }
    function reopen(o) { if (!Saver.locked && !panel) for (const k of keeps) root[k] = o[k]; }
    function close() { panel = ""; powerChoice = ""; history = []; layers = []; innerBack = null; innerBackLabel = ""; previewing = false; }
    Connections {
        target: Screens
        function onUsableChanged() {
            if (root.panel) root.screen = Screens.place(root.screen);
            if (root.peek) root.peekScreen = Screens.place(root.peekScreen);
            if (root.notchMenu) root.notchMenuScreen = Screens.place(root.notchMenuScreen);
            if (Notifs.centerOpen) Notifs.centerScreen = Screens.place(Notifs.centerScreen);
            if (Assistant.open) Assistant.targetScreen = Screens.place(Assistant.targetScreen);
            if (Clipboard.open) Clipboard.screen = Screens.screenNamed(Clipboard.screen?.name);
        }
    }
    // Opened by resting the pointer (the music's art): it folds away when the
    // pointer leaves the island, unless you click to keep it (open()).
    property bool previewing: false
    readonly property bool keyless: previewing || panel === "dictation"
    readonly property var shown: ({ panel: panel, screen: screen, keyless: keyless })
    function preview(name, screenName) { openOn(name, screenName, "pointer", "island", true); }
    // A mode to open the launcher in (":" emoji, ";" glyphs): placed with the
    // cursor after it, not selected, so typing continues the search.
    property string prefill: ""
    property var calcTape: []
    property var calcPin: null
    function tapePush(expr, value) { calcTape = CalcTape.push(calcTape, { expr: expr, value: value, at: Date.now() }); }
    function pinCalc(expr, value) { tapePush(expr, value); calcPin = { expr: expr, value: value }; }
    // Settings opens on this page (a SettingsPanel section id), then forgets it.
    property string settingsPage: ""
    property var settingsRow: null
    function openSettings(page, row) {
        settingsRow = row || null;
        settingsPage = page || "";
        open("settings", "", "key");
    }
    property string shortcutsQuery: ""
    function openShortcuts(q) {
        shortcutsQuery = String(q || "");
        settingsPage = "shortcuts";
        if (panel && screen) openOn("settings", screen, "key");
        else open("settings", "", "key");
    }
    property string calendarTab: ""
    function openCalendar(tab) {
        calendarTab = tab || "";
        if (panel !== "calendar") open("calendar", screen, "key");
    }
    signal overviewRequested()
    property string systemTab: ""
    function openSystem(tab) {
        systemTab = tab || "";
        if (Sections.beside(panel, "system", hostsCenter)) switchTo("system");
        else open("system", "", "key");
    }
    function openWith(prefix) { prefill = prefix; open("launcher", "", "key"); }
    // The theme picker's tab: "themes" or "wallpapers".
    property string themeMode: "themes"
    function themes(mode) {
        themeMode = mode;
        // Used now and then (not a hundred times a day), so it grows open
        // even from the keyboard: the motion shows where it came from.
        Screens.refresh(n => {
            if (PanelToggle.closes(root.shown, "theme", n)) root.close();
            else root.openOn("theme", n, "pointer");
        });
    }
    function toggle(name, screenName, how) {
        if (name === "notifs" || name === "notifications" || name === "controls" || name === "sound" || name === "bluetooth") { open(name, screenName, how); return; }
        name = cleanupRoute(name);
        name = canon(name);
        if (panels.indexOf(name) < 0) return;
        const go = s => {
            if (PanelToggle.closes(root.shown, name, s)) root.close();
            else root.openOn(name, s, how);
        };
        if (screenName) go(screenName); else Screens.refresh(go);
    }

    property var launcherHave: ({})
    property bool launcherHasQalc: false
    property var launcherProviders: []
    property real launcherCapsAt: 0
    function ensureLauncherCaps() {
        if (launcherCapsAt > 0 && Date.now() - launcherCapsAt < Theme.launcherCapsMs) return;
        launcherCapsAt = Date.now();
        launcherCapsSoon.restart();
    }
    Timer { id: launcherCapsSoon; interval: Theme.settleMs; onTriggered: { SettingsIndex.readInputs(); if (!launcherCapsProbe.running) launcherCapsProbe.running = true; } }
    Process {
        id: launcherCapsProbe
        command: ["sh", "-c", 'for c in claude codex devin gemini opencode aider; do command -v "$c" >/dev/null && echo "$c"; done; for d in "${XDG_DATA_HOME:-$HOME/.local/share}/applications" /usr/share/applications; do ls "$d" 2>/dev/null; done | grep -qi "t3" && echo t3; printf "\\036"; command -v qalc >/dev/null && echo y; printf "\\036"; "$1" providers 2>/dev/null; true', "sh", Paths.bin + "/kuwai-ext"]
        stdout: StdioCollector { onStreamFinished: root.takeLauncherCaps(text) }
    }
    function takeLauncherCaps(text) {
        const parts = text.split("\x1e");
        const have = {};
        for (const w of (parts[0] || "").split("\n")) if (w) have[w] = true;
        launcherHave = have;
        launcherHasQalc = (parts[1] || "").trim() === "y";
        try { const p = JSON.parse(parts[2] || "[]"); launcherProviders = Array.isArray(p) ? p : []; } catch (e) {}
    }
    property string agentCatalog: ""
    property real agentCatalogAt: 0
    function listAgentModels() {
        if (modelList.running || Date.now() - agentCatalogAt < Theme.launcherCapsMs) return;
        agentCatalog = "";
        modelList.running = true;
    }
    Process {
        id: modelList
        command: ["timeout", "8", "devin", "models", "list", "--format", "json"]
        stdout: StdioCollector { id: modelOutput }
        onExited: code => {
            root.agentCatalog = code === 0 && modelOutput.text.trim() ? modelOutput.text : "{}";
            root.agentCatalogAt = code === 0 ? Date.now() : 0;
        }
    }

    // ── Launcher frecency ────────────────────────────────────────────────
    // Lives here, not in the launcher: a panel is destroyed the moment it
    // closes, and an async file save finishing into a destroyed object
    // crashed the whole shell (three times, 2026-10-29). Plain text JSON,
    // no JsonAdapter `var` (that path was in the crash too).
    property var uses: ({})
    FileView {
        id: usesFile
        atomicWrites: true
        path: Paths.stateHome + "/kuwai/launcher.json"
        printErrors: false
        onLoaded: { try { const d = JSON.parse(text()); root.uses = d.counts || d || {}; } catch (e) { root.uses = {}; } }
    }
    Timer { id: usesSave; interval: 800; onTriggered: usesFile.setText(JSON.stringify({ counts: root.uses })) }
    property var panelOpens: ({})
    FileView {
        id: opensFile
        atomicWrites: true
        path: Paths.stateHome + "/kuwai/panels.json"
        printErrors: false
        onLoaded: { try { root.panelOpens = PanelCounts.clean(JSON.parse(text()).weeks); } catch (e) { root.panelOpens = {}; } }
    }
    Timer { id: opensSave; interval: 800; onTriggered: opensFile.setText(JSON.stringify({ weeks: root.panelOpens })) }
    function countOpen(name) {
        Qt.callLater(() => {
            if (root.previewing || root.panel !== name) return;
            root.panelOpens = PanelCounts.bump(root.panelOpens, name, Date.now());
            opensSave.restart();
        });
    }
    function frecency(id) {
        const u = uses[id];
        if (!u) return 0;
        return u.n / (1 + (Date.now() - u.t) / 86400000 / 7);
    }
    function used(id) {
        const c = Object.assign({}, uses);
        const u = c[id] || { n: 0, t: 0 };
        c[id] = { n: u.n + 1, t: Date.now() };
        uses = c;
        usesSave.restart();
    }

    IpcHandler {
        target: "apps"
        function open(desktopId: string): bool {
            const entry = DesktopEntries.byId(desktopId);
            if (!entry || entry.id !== desktopId || entry.noDisplay || !entry.command.length) return false;
            Apps.launch(entry);
            return true;
        }
    }

    property var launcherSearches: []
    property string launcherLast: ""

    signal unhideRequested()
    signal restoreOneRequested(string key)
    function unhide() { unhideRequested(); }
    function restoreOne(key) { if (key) restoreOneRequested(key); }

    IpcHandler {
        target: "island"
        function toggle(panel: string): void { root.toggle(panel, "", "key"); }
        function open(panel: string): void { root.open(panel, "", "key"); }
        function launch(text: string): void { root.openWith(text); }
        function close(): void { root.close(); }
        function back(): void { root.back(); }
        function window(name: string, page: string): void {
            if (Saver.locked || (name !== "settings" && name !== "agents")) return;
            if (name === "settings" && page) { root.settingsRow = null; root.settingsPage = page; }
            root.closePeek();
            root.closeNotchMenu();
            root.toWindow(name, false, true);
        }
        function settings(page: string): void { root.openSettings(page); }
        function themes(mode: string): void { root.themes(mode || "themes"); }
        function menu(): void { root.toggleNotchMenu(""); }
        function unhide(): void { root.unhide(); }
        function restore(key: string): void { root.restoreOne(key); }
        function state(): string { return root.panel ? root.panel + " " + root.screen : "none"; }
    }

    function closeSpecial() {
        for (const m of Hyprland.monitors.values) {
            const sp = m.lastIpcObject && m.lastIpcObject.specialWorkspace;
            const raw = sp && sp.name ? String(sp.name) : "";
            const shortName = raw.replace(/^special:/, "");
            if (shortName && /^[A-Za-z0-9._-]+$/.test(shortName)) {
                Hyprland.dispatch("hl.dsp.workspace.toggle_special(" + JSON.stringify(shortName) + ")");
            }
        }
    }

    Timer {
        id: focusNew
        property string addr: ""
        interval: 120
        onTriggered: {
            root.closeSpecial();
            Hyprland.dispatch("hl.dsp.focus({window = 'address:0x" + addr + "'})");
        }
    }
}
