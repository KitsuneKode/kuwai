// Themes and wallpapers, grown out of the island (Super+Shift+T, Super+Shift+W;
// replaces HyDE's rofi selectors). HyDE still does the switching (GTK, kitty,
// Hyprland, wallbash); kuwai follows on its own, because its accent is
// read from the wallpaper's palette. Favourites (★, or F) sort first.
//
//   Themes   Wallpapers                                   Abyssal Wave
//   ┌───────┐ ┌───────┐ ┌───────┐ ┌───────┐
//   │ image │ │ image │ │ image │ │ image │      ← ↑ → ↓ choose, ↵ apply,
//   └───────┘ └───────┘ └───────┘ └───────┘        Tab switch, F favourite
//   ● Dracula ★ ● Nord   …
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services
import qs.modules.screensaver
import qs.components.ui as Ui
import "../../services/keynav.mjs" as Nav

FocusScope {
    id: picker
    focus: true
    readonly property bool holdOpen: true
    implicitWidth: Theme.panelXL
    readonly property real galleryH: Math.min(Theme.panelMaxH, 66 + 3 * (Math.round(Math.floor((Theme.panelXL - 32 - 330) / 4) * 0.5625) + 40)
        + 40 + (Theme.textScale > 1.5 ? 80 : Theme.textScale > 1.1 ? 30 : 0) + (mode === "wallpapers" ? Theme.sp(Theme.s5 * 2) : 0))
    implicitHeight: showPacks && packLoader.item ? Math.max(galleryH, packLoader.y + packLoader.item.implicitHeight + Theme.s4) : galleryH

    property bool previewPlaying: false
    onCurrentChanged: { previewPlaying = false; if (grid.currentIndex !== current) grid.currentIndex = current; }
    property string mode: Island.themeMode || "themes"      // themes | wallpapers | lock | live | saver
    property string lockTarget: "both"
    readonly property string lockSurface: lockTarget === "login" ? "login" : "lock"
    readonly property bool lockLoginSplit: !!(info.loginWallpaper && info.loginWallpaper !== (info.lockWallpaper || ""))
    onLockTargetChanged: if (mode === "lock" && !touched && !loading) { current = Math.max(0, items.findIndex(x => isItemCurrent(x))); grid.positionViewAtIndex(current, GridView.Center); }
    property string wallTarget: ""
    property string liveOutput: ""
    property var liveDisplays: Quickshell.screens.map(s => s.name)
    readonly property string pondOutput: liveOutput || activeScreen || liveDisplays.find(name => /^eDP-|^LVDS-/.test(name)) || liveDisplays[0] || ""
    function targetAvailable(output) {
        if (!output || liveDisplays.includes(output)) return true;
        applyError = output + " disconnected. Choose another screen.";
        return false;
    }
    property bool showPacks: false
    function togglePacks() { if (showPacks) closePacks(); else openPacks(); }
    function openPacks() {
        guide = false;
        closeFilter();
        showPacks = true;
        WallpaperPacks.refresh();
    }
    function closePacks() {
        if (!showPacks) return;
        showPacks = false;
        Qt.callLater(picker.toGrid);
    }
    onShowPacksChanged: showPacks ? Island.pushLayer("themes-packs", "Wallpapers", () => picker.closePacks(), false) : Island.popLayer("themes-packs")
    Connections {
        target: WallpaperPacks
        function onInstalled() { if (picker.listed) relist.restart(); }
    }
    readonly property string activeScreen: Island.screen || Screens.focusedName || ""
    readonly property var wallTargets: (info.monitors || []).length
        ? info.monitors.filter(m => m && m.name && m.identity && liveDisplays.includes(m.name))
        : Quickshell.screens.map(s => ({ name: s.name, description: [s.manufacturer, s.model].filter(x => x).join(" "), identity: "", custom: false }))
    readonly property var wallTargetInfo: wallTargets.find(m => m.name === wallTarget) || null
    onWallTargetChanged: if (mode === "wallpapers" && !touched && !loading) { current = Math.max(0, items.findIndex(x => isItemCurrent(x))); grid.positionViewAtIndex(current, GridView.Center); }
    function cycleWallTarget() {
        const ids = [""].concat(wallTargets.map(m => m.name));
        wallTarget = ids[(ids.indexOf(wallTarget) + 1) % ids.length];
    }
    function screenLabel(m) {
        if (!m) return "All screens";
        const what = /^(eDP|LVDS|DSI)-/.test(m.name) ? "Built-in" : String(m.identity || m.description || "").trim();
        return what ? m.name + " · " + what : m.name;
    }
    function screenShort(m) {
        if (!m) return "All screens";
        if (Theme.textScale >= 1.5) return m.name;
        const what = /^(eDP|LVDS|DSI)-/.test(m.name) ? "Built-in" : String(m.identity || m.description || "").trim().split(/\s+/)[0] || "";
        return what ? m.name + " · " + what : m.name;
    }
    property bool targetsOpen: false
    readonly property var targetEntries: [{ kind: "checkbox", text: "All screens", checked: wallTarget === "", toggled: () => picker.wallTarget = "" }, { kind: "separator" }]
        .concat(wallTargets.map(m => ({
            kind: "checkbox", text: screenLabel(m), checked: wallTarget === m.name,
            shortcut: m.name === activeScreen ? "This screen" : m.custom ? "Own picture" : "",
            toggled: () => picker.wallTarget = m.name
        })))
    function openTargets() {
        if (targetMenu.open) { targetMenu.close(); return; }
        targetMenu.popup();
        const lit = targetMenu.entries.findIndex(e => e.checked);
        if (targetMenu.overlay && lit >= 0) targetMenu.overlay.current = lit;
    }
    readonly property var dayNightPair: {
        const dn = info.dayNight || {};
        return (wallTarget ? (dn.screens || {})[wallTarget] : dn.default) || ({ day: "", night: "" });
    }
    function dayNightOf(it) {
        if (!it || !it.path || mode !== "wallpapers" || !Settings.wallDayNight) return "";
        if (dayNightPair.day === it.path) return "day";
        if (dayNightPair.night === it.path) return "night";
        return it.variant === "day" || it.variant === "night" ? it.variant : "";
    }
    function pairWall(phase) {
        const it = onIt;
        if (!it || !it.path || mode !== "wallpapers" || pairer.running || !targetAvailable(wallTarget)) return;
        const clear = dayNightPair[phase] === it.path;
        const command = useLook ? [bin, "set-day-night", phase, clear ? "--clear" : it.path] : [bin, "daynight", phase, clear ? "--clear" : it.path];
        if (wallTarget) command.push("--output", wallTarget);
        touched = true;
        applyError = "";
        pairer.note = (phase === "day" ? "Day" : "Night") + (clear ? " picture cleared" : " picture set") + (wallTarget ? " for " + wallTarget : "");
        pairer.command = command;
        pairer.running = true;
    }
    function applyLabel(it) {
        if (!it) return "";
        if (isItemCurrent(it)) return mode === "wallpapers" && wallTarget ? "In use on " + wallTarget : "In use";
        if (mode === "wallpapers") return wallTarget ? "Apply to " + wallTarget : "Apply";
        if (mode === "lock") return lockTarget === "lock" ? "Apply to lock" : lockTarget === "login" ? "Apply to login" : "Apply to both";
        if (mode === "live") return it.off ? "Turn off" : it.interactive ? "Start" : "Play";
        return mode === "saver" ? "Use" : "Apply";
    }
    function lockBadge(it) {
        if (!it || mode !== "lock") return "";
        const lw = info.lockWallpaper || "";
        const gw = info.loginWallpaper || "";
        if (it.follow) {
            if (lockTarget === "login") return gw === "" ? "Following lock" : "";
            return lw === "" && gw === "" ? "In use" : lw === "" ? "Lock" : "";
        }
        if (!it.path) return "";
        const onLock = lw !== "" && it.path === lw;
        const onLogin = gw !== "" ? it.path === gw : onLock;
        if (onLock && onLogin) return "In use";
        if (onLock) return "Lock";
        if (onLogin) return "Login";
        return "";
    }
    function isItemCurrent(it) {
        if (!it) return false;
        if (mode === "themes" && info.current) return it.name === info.current;
        if (mode === "live") {
            if (it.interactive) return !!pondOutput && LiveWallState.forOutput(pondOutput).mode === "pond";
            const active = liveOutput ? [liveOutput] : liveDisplays;
            return active.length > 0 && active.every(output => {
                const choice = LiveWallState.forOutput(output);
                return choice.mode === "video" && choice.path === (it.path || "") && (!!choice.path || !!it.off);
            });
        }
        if (mode === "lock") {
            const lw = info.lockWallpaper || "";
            const gw = info.loginWallpaper || "";
            if (lockTarget === "login") return it.follow ? gw === "" : (gw !== "" && it.path === gw);
            if (lockTarget === "lock") return it.follow ? lw === "" : (lw !== "" && it.path === lw);
            return gw === "" && (it.follow ? lw === "" : (lw !== "" && it.path === lw));
        }
        if (mode === "wallpapers" && info.screenWallpapers) {
            if (wallTarget && info.screenWallpapers[wallTarget]) return it.path === info.screenWallpapers[wallTarget];
            const paths = Object.values(info.screenWallpapers);
            if (paths.length) return paths.every(path => path === it.path);
        }
        return !!it.current;
    }
    readonly property var modes: ["themes", "wallpapers", "lock", "live", "saver"]
    function displayName(it) {
        if (!it || !it.name) return "";
        if (it.follow || mode === "themes" || mode === "saver")
            return String(it.name).replace(/-/g, " ");
        const clean = String(it.name).replace(/^[0-9]+[-_]/, "").replace(/[-_]lock$/i, "").replace(/[-_]+/g, " ").trim();
        return clean ? clean.charAt(0).toUpperCase() + clean.slice(1) : String(it.name).replace(/-/g, " ");
    }
    function internalRender(name) {
        return /koipond.*-(laptop|quality)(-[0-9]+)?$/i.test(String(name || ""));
    }
    readonly property string themeLockStem: {
        const cur = (info.themes || []).find(t => t.current);
        return cur && cur.pair && cur.pair.lock ? cur.pair.lock : "";
    }
    readonly property var lockItems: {
        const walls = info.wallpapers || [];
        const activeWall = walls.find(w => w.current) || walls[0] || null;
        const lockWallItem = info.lockWallpaper ? walls.find(w => w.path === info.lockWallpaper) : null;
        const followRef = lockTarget === "login" ? (lockWallItem || activeWall) : activeWall;
        const followCard = {
            name: lockTarget === "login" ? "Follow lock" : "Follow desktop",
            path: "",
            thumb: followRef ? (followRef.thumb || followRef.path || "") : "",
            thumbPending: false,
            follow: true,
            followLabel: lockTarget === "login" ? "Auto · Lock" : "Auto · Desktop",
            current: lockTarget === "login" ? !(info.loginWallpaper || "") : !(info.lockWallpaper || "")
        };
        const stem = themeLockStem;
        const ranked = walls.slice().sort((a, b) => {
            const am = stem && a.name === stem ? 1 : 0;
            const bm = stem && b.name === stem ? 1 : 0;
            return bm - am;
        });
        return [followCard].concat(ranked.map(w => Object.assign({}, w, { themeLock: !!stem && w.name === stem })));
    }
    function previewLockOrLogin() {
        const it = onIt;
        const activeWall = (info.wallpapers || []).find(w => w.current) || (info.wallpapers || [])[0] || null;
        const fallbackWall = lockSurface === "login" && info.lockWallpaper ? info.lockWallpaper : (activeWall && activeWall.path ? activeWall.path : (Hyde.wallpaper || ""));
        const wall = it && it.path ? it.path : fallbackWall;
        const cmd = ["env", "QSG_RENDER_LOOP=basic", "KUWAI_GREETER_FACE=" + home + "/.face"];
        if (wall) cmd.push("KUWAI_GREETER_WALL=" + wall);
        if (lockSurface === "lock") cmd.push("KUWAI_GREETER_DEMO=lock");
        cmd.push("qs", "-p", Quickshell.shellDir + "/greeter.qml");
        Quickshell.execDetached(cmd);
        said(lockSurface === "lock" ? "Lock screen preview opened · Esc closes" : "Login screen preview opened · Esc closes");
    }
    readonly property real galleryTop: mode === "wallpapers" ? head.y + head.height + Theme.s3 : 66
    // Live wallpapers (bin/kuwai-wall json), with "Off" first: back to the still one.
    property var live: []
    readonly property var pondClip: live.slice().reverse().find(c => c.name === "koipond-natural-7")
    readonly property var pondCard: Object.assign({}, pondClip || {}, {
        name: "Koi pond", pond: true, thumb: (pondClip || {}).thumb || Quickshell.shellDir + "/assets/screensaver/koipond.jpg"
    })
    readonly property bool pondSelected: mode === "live" && !!onIt && !!onIt.pond
    readonly property bool needsRender: pondSelected && !onIt.path
    readonly property var interactiveCard: ({ name: "Interactive pond", interactive: true, thumb: Quickshell.shellDir + "/assets/screensaver/koipond.jpg" })
    readonly property var liveItems: [{ name: "Off", path: "", thumb: "", off: true }, pondCard, interactiveCard].concat(live.filter(c => c !== pondClip && !internalRender(c.name)))
    Connections {
        target: KoiRender
        function onFinished() {
            if (picker.mode === "live") liveLister.running = true;
            if (picker.mode === "saver") saverLister.running = true;
        }
    }
    Process {
        id: liveLister
        running: picker.mode === "live" || picker.mode === "saver" || (picker.mode === "themes" && !picker.liveListed)
        command: [Paths.bin + "/kuwai-wall", "json"]
        stdout: StdioCollector {
            onStreamFinished: {
                const selected = picker.touched && picker.onIt ? picker.onIt.name : "";
                try { picker.live = JSON.parse(text); } catch (e) {}
                picker.liveListed = true;
                if (picker.mode === "live") {
                    const prior = picker.items.findIndex(x => x.name === selected);
                    picker.current = prior >= 0 ? prior : Math.max(0, picker.items.findIndex(x => picker.isItemCurrent(x)));
                }
                if (picker.live.some(x => !x.thumb)) thumbsLater.restart();
            }
        }
    }
    property bool liveListed: false
    readonly property bool liveWaiting: mode === "live" && (!liveListed || live.some(x => !x.thumb))
    Timer { id: thumbsLater; interval: 1500; onTriggered: if (picker.mode === "live" && !liveLister.running) liveLister.running = true }
    // Screensavers: Dusk and Borealis (drawn live), every film in the folder (drop an .mp4
    // in, it's listed), your live wallpaper, or the still one. ↵ uses it,
    // P shows it now. Settings → Screensaver has when and after how long.
    readonly property string saverDir: Quickshell.env("HOME") + "/.local/share/kuwai-data/screensavers"
    property var clips: []
    Process {
        id: saverLister
        running: picker.mode === "saver" || (picker.mode === "themes" && picker.clips.length === 0)
        command: ["sh", "-c", 'cd "$1" 2>/dev/null && for f in *.mp4; do [ -e "$f" ] && echo "${f%.mp4}"; done', "saver", picker.saverDir]
        stdout: StdioCollector {
            onStreamFinished: {
                picker.clips = text.split("\n").filter(x => x);
                if (picker.mode === "saver" && !picker.touched) picker.current = Math.max(0, picker.items.findIndex(x => x.current));
            }
        }
    }
    function clipName(c) {
        const koi = /^[0-9]+-koipond-(natural|garden|lagoon|ink)-([0-9]+)$/.exec(c);
        if (koi) return "Night · Koi pond" + (koi[1] + koi[2] === "natural7" ? "" : ", " + koi[1] + " " + koi[2]);
        return "Night · " + (({ "smoke-soft": "Smoke", "stars-lake": "Stars" })[c] || c.replace(/[-_]/g, " ").replace(/^./, x => x.toUpperCase()));
    }
    readonly property var saverItems: {
        const st = Settings.screensaverStyle || "still", clip = Settings.screensaverClip || "smoke-soft";
        const liveThumb = (live.find(x => x.current) || {}).thumb || "";
        // Dusk is drawn, so its picture ships with it (it looked in your films'
        // folder, where none was: a blank card).
        return [{ name: "Dusk", style: "dusk", thumb: Quickshell.shellDir + "/assets/screensaver/dusk.jpg", current: st === "dusk" },
                { name: "Borealis", style: "borealis", thumb: Quickshell.shellDir + "/assets/screensaver/borealis.jpg", current: st === "borealis" },
                { name: "Flow", style: "flow", thumb: Quickshell.shellDir + "/assets/screensaver/flow.jpg", current: st === "flow" }]
            .concat(clips.filter(c => !internalRender(c)).map(c => ({ name: clipName(c), style: "night", clip: c, thumb: saverDir + "/" + c + ".jpg", current: st === "night" && clip === c })))
            .concat([{ name: "Live wallpaper", style: "live", thumb: liveThumb, current: st === "live" },
                     { name: "Still wallpaper", style: "still", thumb: Hyde.wallpaper, current: st === "still" },
                     { name: "Photos", style: "photos", thumb: Quickshell.shellDir + "/assets/screensaver/photos.jpg", current: st === "photos" }]);
    }
    // What the preview pane can play for the one you're on: a live wallpaper's
    // loop, a screensaver's film, or a drawn scene (Dusk, Borealis) run small.
    // Space (or the button) plays and stops it. Until now only Live had a
    // preview, by pointer only; a screensaver could be seen only by P, which
    // closed the picker and showed whichever one was already set.
    readonly property var onIt: items[current] || null
    function awaitsDownload(it) { return !!it && mode === "themes" && !it.thumb && !it.thumbPending; }
    readonly property string previewPath: !onIt ? "" : mode === "live" ? (onIt.path || "")
        : mode !== "saver" ? "" : onIt.clip ? saverDir + "/" + onIt.clip + ".mp4"
        : onIt.style === "live" ? ((live.find(x => x.current) || {}).path || "") : ""
    readonly property string previewScene: mode === "saver" && onIt && (onIt.style === "dusk" || onIt.style === "borealis" || onIt.style === "flow") ? onIt.style : ""
    readonly property bool canPreview: previewPath !== "" || previewScene !== ""
    // P: use the one you're on, then show it full screen (it shows what is
    // set, so it is set first; it used to show the old one).
    function previewSaver() {
        if (mode === "saver") apply(current);
        Island.close();
        Quickshell.execDetached(["sh", "-c", 'sleep 0.35; exec "$1" screensaver start', "saver", Paths.bin + "/kuwai"]);
    }

    // ── How to add your own (? or the header button): per tab, the steps,
    // the command (click: copied), the folder (Open), and what's worth adding.
    property bool guide: false
    onGuideChanged: guide ? Island.pushLayer("themes-guide", "Themes", () => { picker.guide = false; }) : Island.popLayer("themes-guide")
    Component.onDestruction: { Island.popLayer("themes-filter"); Island.popLayer("themes-packs"); Island.popLayer("themes-guide"); }
    property string copied: ""
    Timer { id: copiedFor; interval: 1600; onTriggered: picker.copied = "" }
    function copyCmd(t) { Quickshell.execDetached(["sh", "-c", 'printf %s "$1" | wl-copy', "copy", t]); copied = t; copiedFor.restart(); }
    readonly property string home: Quickshell.env("HOME")
    readonly property var guides: ({
        themes: Hyde.present ? { title: "Add a theme",
            steps: ["Find a HyDE theme repository (search “hyde theme” on GitHub).", "Run the command with its name and URL.", "It appears here on the next open; ↵ applies it."],
            cmd: home + "/.local/lib/hyde/theme.patch.sh \"Theme-Name\" https://github.com/User/Repository",
            folder: home + "/.config/hyde/themes",
            worth: "One clear accent on near-black: the island keeps color for state." } : { title: "Add a theme",
            steps: ["Install any kuwai theme git repository.", "Run kuwai-look install with the repository URL.", "It appears here on the next open; ↵ applies it."],
            cmd: "kuwai-look install https://github.com/User/kuwai-theme",
            folder: home + "/.local/share/kuwai-data/themes",
            worth: "One clear accent on near-black: the island keeps color for state." },
        wallpapers: Hyde.present ? { title: "Add a wallpaper",
            steps: ["Pick an image at least 2560×1440 (PNG or JPG).", "Copy it into this theme's wallpapers folder.", "Reopen this tab; ↵ sets it, Colors can follow it."],
            cmd: "cp ~/Pictures/my-wallpaper.png \"" + home + "/.config/hyde/themes/" + (info.current || "THEME") + "/wallpapers/\"",
            folder: home + "/.config/hyde/themes/" + (info.current || "") + "/wallpapers",
            worth: "A calm, dark top edge: the island and its text sit there." } : { title: "Add a wallpaper",
            steps: ["Pick an image at least 2560×1440 (PNG or JPG).", "Drop it into your Pictures/wallpapers folder.", "Reopen this tab; ↵ sets it and recolors the desktop."],
            cmd: "kuwai-look set-wallpaper ~/Pictures/my-wallpaper.png",
            folder: home + "/Pictures/wallpapers",
            worth: "A calm, dark top edge: the island and its text sit there." },
        lock: Hyde.present ? { title: "Lock & login wallpaper",
            steps: ["Pick “Follow desktop” or any wallpaper for the lock and login screens.", "Toggle Lock screen / Login screen under the preview to check clock contrast.", "Press Space (or Open preview) to open a safe full-window preview · Esc closes."],
            cmd: "kuwai-themes lockwall ~/Pictures/lock-frame.jpg",
            folder: home + "/.config/hyde/themes/" + (info.current || "") + "/wallpapers",
            worth: "A dark, calm upper centre keeps the clock crisp without shading." } : { title: "Lock & login wallpaper",
            steps: ["Pick “Follow desktop” or any wallpaper for the lock and login screens.", "Toggle Lock screen / Login screen under the preview to check clock contrast.", "Press Space (or Open preview) to open a safe full-window preview · Esc closes."],
            cmd: "kuwai-look lockwall ~/Pictures/lock-frame.jpg",
            folder: home + "/Pictures/wallpapers",
            worth: "A dark, calm upper centre keeps the clock crisp without shading." },
        live: { title: "Add a live wallpaper",
            steps: ["Any video works (MP4/WebM); slow and dark looks best.", "kuwai makes it loop without a seam and sizes it for your screens.", "Wallpaper Engine videos: kuwai-wall import <workshop folder>."],
            cmd: "kuwai wall add ~/Videos/clip.mp4 \"name\"",
            folder: home + "/Pictures/live-wallpapers",
            worth: "Slow motion, dark tones; it pauses when windows cover it." },
        saver: { title: "Add a screensaver",
            steps: ["Any video: smoke, stars, aurora, ink in water.", "kuwai saver plays it at half speed, forward then back (no seam).", "Pick it here as “Night · Name”; P uses it and shows it now."],
            cmd: "kuwai saver add ~/Videos/clip.mp4 name",
            folder: home + "/.local/share/kuwai-data/screensavers",
            worth: "Mostly black with slow movement: kind to OLED, never distracting." }
    })
    readonly property var guideNow: guides[mode] || guides.themes

    property var info: ({ current: "", themes: [], wallpapers: [] })
    property bool loading: true
    property bool searchOpen: false
    property string searchQuery: ""
    readonly property bool useLook: !Hyde.present
    readonly property string bin: Paths.bin + (useLook ? "/kuwai-look" : "/kuwai-themes")
    readonly property var favs: Settings.favoriteThemes || []
    readonly property var baseItems: mode === "saver" ? saverItems
        : mode === "live" ? liveItems
        : mode === "lock" ? lockItems
        : mode === "themes"
        ? info.themes.slice().sort((a, b) => (favs.includes(b.name) - favs.includes(a.name)) || a.name.toLowerCase().localeCompare(b.name.toLowerCase()))
        : info.wallpapers
    readonly property var items: {
        const q = searchQuery.trim().toLowerCase();
        if (!q || !listed) return baseItems;
        return baseItems.filter(it => String(it.name || "").replace(/-/g, " ").toLowerCase().includes(q));
    }
    property int current: 0
    property string colorMode: (info.modes || ["theme", "auto", "dark", "light"])[info.mode || 0]
    function setColorMode(id) {
        if (id === colorMode) return;
        if (applicator.running) return;
        applyError = "";
        applicator.command = useLook ? [bin, "mode", id] : [bin, "colormode", id, "--wait"];
        applicator.running = true;
        relist.restart();
    }

    // Opening shows the last listing at once (kuwai-themes keeps it in
    // ~/.cache/kuwai/themes-list.json; this panel is destroyed on close, so it
    // used to start from nothing every time), then the fresh one replaces it.
    // Only the very first open, with no listing kept yet, shows the skeleton.
    Process {
        running: !picker.useLook
        command: ["cat", (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/kuwai/themes-list.json"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (picker.loading && text) {
                    try { picker.took(JSON.parse(text)); } catch (error) {}
                }
            }
        }
    }
    Component.onCompleted: Qt.callLater(() => { picker.settled = true; if (picker.targetsOpen) picker.openTargets(); })
    // Built: from here a change fades (the skeleton giving way to the cards);
    // an open that had the kept listing from the start shows it, no fade.
    property bool settled: false
    // The selection moved by hand: a fresh listing keeps it (by name), not
    // the one in use.
    property bool touched: false
    function took(listing) {
        const was = items[current];
        info = listing;
        loading = false;
        let i = touched && was ? items.findIndex(x => x.name === was.name) : -1;
        if (i < 0) i = items.findIndex(x => isItemCurrent(x));
        current = Math.max(0, i);
        const keep = touched;
        Qt.callLater(() => grid.positionViewAtIndex(picker.current, keep ? GridView.Contain : GridView.Center));
        if (thumbsPending && thumbPolls < thumbPollLimit) thumbPoll.restart();
        else thumbPolls = 0;
    }
    readonly property bool thumbsPending: (info.themes || []).some(t => t.thumbPending) || (info.wallpapers || []).some(w => w.thumbPending)
    property int thumbPolls: 0
    readonly property int thumbPollLimit: 40
    Timer {
        id: thumbPoll
        interval: thumbsLater.interval
        onTriggered: if (picker.visible && picker.thumbsPending && !lister.running) { picker.thumbPolls++; lister.running = true; }
    }
    Process {
        id: lister
        running: true
        command: [picker.bin, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                let listing = null;
                try { listing = JSON.parse(text); } catch (e) {}
                if (listing) picker.took(listing);
                else picker.loading = false;      // nothing to show: the empty state says so
            }
        }
    }
    // One sweep for every placeholder (Skeleton.phase), only while loading.
    property real sheen: 0
    NumberAnimation on sheen {
        running: (picker.loading || picker.liveWaiting || (picker.listed && picker.thumbsPending)) && picker.visible && !Theme.reduceMotion
        from: 0; to: 1
        duration: Theme.shimmerMs
        loops: Animation.Infinite
    }
    readonly property bool listed: mode === "themes" || mode === "wallpapers" || mode === "lock"     // what kuwai-themes lists
    onModeChanged: { touched = false; searchOpen = false; searchQuery = ""; showPacks = false; previewPlaying = false; current = Math.max(0, items.findIndex(x => isItemCurrent(x))); grid.positionViewAtIndex(current, GridView.Center); }

    function apply(i) {
        const it = items[i];
        if (!it) return;
        const nice = it.name.replace(/-/g, " ");
        if (applicator.running) { said("Still applying " + applyingName.replace(/-/g, " ") + "…"); return; }
        applyError = "";
        if (mode === "saver") {
            Settings.set("screensaverStyle", it.style);
            if (it.clip) Settings.set("screensaverClip", it.clip);
            said("Screensaver: " + nice);
            return;
        }
        if (mode === "live") {
            if (!targetAvailable(it.interactive ? pondOutput : liveOutput)) return;
            if (it.pond && !it.path) {
                current = i;
                touched = true;
                KoiRender.start();
                return;
            }
            if (it.interactive || liveOutput) {
                if (it.interactive && !pondOutput) return;
                applyingName = it.name;
                applyingLive = true;
                const command = [Paths.bin + "/kuwai-wall"];
                if (it.interactive) command.push("pond", pondOutput, pondClip ? pondClip.path : "");
                else if (it.off) command.push("off", "--output", liveOutput);
                else command.push("play", it.path, "--output", liveOutput);
                applicator.command = command;
                applicator.running = true;
                return;
            }
            if (it.off) WallFx.liveOff();
            else WallFx.playLive(it.path);
            relive.restart();
            said(it.off ? "Live wallpaper off" : "Live wallpaper: " + nice);
            Island.close();
            return;
        }
        if (mode === "wallpapers" && !targetAvailable(wallTarget)) return;
        applyingName = it.name;
        if (mode === "themes") {
            const pair = it.pair || null;
            if (pair) {
                if (pair.saver && clips.indexOf(pair.saver) >= 0)
                    Settings.set("screensaverClip", pair.saver);
                if (live.some(x => x.current) && Array.isArray(pair.live)) {
                    const match = pair.live
                        .map(s => live.find(x => x.path && x.path.split("/").pop().replace(/\.[^.]+$/, "") === s))
                        .find(x => !!x);
                    if (match && !match.current) {
                        WallFx.playLive(match.path);
                        relive.restart();
                    }
                }
            }
            if (useLook) {
                applicator.environment = ({});
                applicator.command = [bin, "theme", it.name];
                applicator.running = true;
                return;
            }
            const name = it.name;
            WallFx.play(Hyde.config + "/themes/" + name + "/wall.set", () => Quickshell.execDetached(["env", "WALLPAPER_AWWW_TRANSITION_DEFAULT=none", bin, "theme", name]), false, [], null, "theme");
            applyingName = "";
            said(nice + " applied");
            relist.restart();
            Island.close();
            return;
        }
        if (mode === "lock") {
            applyingName = displayName(it);
            applicator.environment = ({});
            applicator.command = useLook
                ? [bin, "set-lock-wallpaper", "--target", lockTarget, it.follow ? "--follow" : it.path]
                : [bin, "lockwall", "--target", lockTarget, it.follow ? "--follow" : it.path];
            applicator.running = true;
            return;
        }
        // A wallpaper: the shell plays the change (services/WallFx: the new
        // picture grows out of the island); awww's own transition is off.
        WallFx.playWallpaper(it.path, wallTarget);
        relist.restart();
        Island.close();
    }
    // What an apply did, said where you are looking: which one is being
    // applied (and a turning mark on its card), that it landed, or why it
    // didn't. A screensaver or a live wallpaper used to change with no sign at
    // all; a theme said "Applying…" in small type and, on failure, "Couldn't
    // apply the selection" without the reason.
    property string applyError: ""
    property string applyingName: ""
    property bool applyingLive: false
    property string applyNote: ""
    function said(text) { applyNote = text; noteFor.restart(); }
    Timer { id: noteFor; interval: 2400; onTriggered: picker.applyNote = "" }
    Process {
        id: applicator
        stderr: StdioCollector { id: applyErr }
        onExited: (code, status) => {
            const nice = picker.applyingName.replace(/-/g, " ");
            if (code === 0) {
                picker.applyError = "";
                picker.said(nice ? nice + " applied" : "Colors updated");
                if (!picker.applyingLive) Hyde.refresh();
                if (picker.useLook && !picker.applyingLive) Theme.reloadLook();
                if (picker.mode === "themes" || picker.applyingLive) Island.close();
            }
            else {
                const why = String(applyErr.text || "").split("\n").map(x => x.trim()).filter(x => x).pop() || "";
                picker.applyError = "Couldn't apply " + (nice || "colors") + (why ? ": " + why.slice(0, 120) : "") + " · ↵ tries again";
            }
            picker.applyingName = "";
            picker.applyingLive = false;
            lister.running = true;
        }
    }
    Process {
        id: pairer
        property string note: ""
        onExited: code => {
            if (code === 0) picker.said(pairer.note);
            else picker.applyError = "Couldn't save the day and night pictures";
            lister.running = true;
        }
    }
    Timer { id: relist; interval: 2500; onTriggered: { Hyde.refresh(); lister.running = true; } }
    Timer { id: relive; interval: 600; onTriggered: { liveLister.running = false; liveLister.running = true; } }
    function toggleFav(i) {
        const it = items[i];
        if (!it || mode !== "themes") return;
        const f = favs.slice();
        const k = f.indexOf(it.name);
        if (k >= 0) f.splice(k, 1); else f.push(it.name);
        Settings.set("favoriteThemes", f);
        touched = true;
        Qt.callLater(() => picker.reselect(it.name));
    }
    function reselect(name) {
        const j = items.findIndex(x => x.name === name);
        if (j < 0) return;
        current = j;
        grid.positionViewAtIndex(j, GridView.Contain);
    }
    property Item cards: null
    function toGrid() {
        searchInput.focus = false;
        picker.forceActiveFocus();
        if (picker.cards) picker.cards.forceActiveFocus(Qt.TabFocusReason);
    }
    property bool filterPicking: false
    function openFilter(text) {
        if (!listed || guide) return;
        searchOpen = true;
        filterPicking = false;
        if (text) { searchQuery = searchQuery + text; current = 0; }
        searchInput.forceActiveFocus();
        searchInput.cursorPosition = searchInput.length;
    }
    function closeFilter() {
        searchOpen = false;
        searchQuery = "";
        filterPicking = false;
    }
    function filterBack() {
        if (searchQuery !== "") { searchQuery = ""; current = 0; filterPicking = false; return true; }
        searchOpen = false;
        return false;
    }
    function filterStep(dir) {
        if (!items.length) return;
        touched = true;
        if (!filterPicking) {
            if (dir < 0) return;
            filterPicking = true;
            current = Math.max(0, Math.min(items.length - 1, current));
        } else if (dir < 0 && current === 0) filterPicking = false;
        else current = Math.max(0, Math.min(items.length - 1, current + dir));
        grid.positionViewAtIndex(current, GridView.Contain);
    }
    onSearchOpenChanged: {
        if (searchOpen) Island.pushLayer("themes-filter", "", () => picker.filterBack(), false);
        else { Island.popLayer("themes-filter"); filterPicking = false; if (searchInput.activeFocus) toGrid(); }
    }

    readonly property int cols: Theme.textScale > 1.5 ? 2 : 4
    readonly property int pageRows: Math.max(1, Math.floor(grid.height / Math.max(1, grid.cellHeight)))
    function show(i) {
        touched = true;
        current = i;
        grid.positionViewAtIndex(i, GridView.Contain);
    }
    property ListKeys gridKeys: ListKeys {
        axis: "grid"
        columns: picker.cols
        page: picker.pageRows
        activate: false
        count: picker.items.length
        current: picker.current
        onMoved: i => picker.show(i)
    }
    function verb(k) {
        if (k === Qt.Key_G && mode === "wallpapers") { togglePacks(); return true; }
        if (k === Qt.Key_S && mode === "wallpapers" && (wallTargets.length > 1 || wallTarget)) { cycleWallTarget(); return true; }
        if (k === Qt.Key_F && mode === "themes") { toggleFav(current); return true; }
        if (k === Qt.Key_P && mode === "saver") { previewSaver(); return true; }
        if (k === Qt.Key_P && mode === "lock") { previewLockOrLogin(); return true; }
        return false;
    }
    function gridKey(event) {
        const k = event.key, m = event.modifiers;
        const step = Nav.tabCycle(k, m);
        if (step) { mode = modes[Nav.cycleIndex(modes.indexOf(mode), modes.length, step)]; return true; }
        if (showPacks) return Nav.bare(m) && k === Qt.Key_G && verb(k);
        if (k === Qt.Key_Question || (k === Qt.Key_Slash && (m & Qt.ShiftModifier))) { guide = !guide; return true; }
        const navKey = Nav.navigates(k, gridKeys.options()) || Nav.activates(k);
        if (guide) return navKey && !Nav.chorded(m);
        if (((k === Qt.Key_Slash && Nav.bare(m)) || (k === Qt.Key_F && (m & Qt.ControlModifier) && !(m & (Qt.AltModifier | Qt.MetaModifier | Qt.ShiftModifier)))) && listed) { openFilter(""); return true; }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (!event.isAutoRepeat && !Nav.chorded(m)) apply(current); return true; }
        if (k === Qt.Key_Space && mode === "lock") { if (onIt && !event.isAutoRepeat && !Nav.chorded(m)) previewLockOrLogin(); return true; }
        if (k === Qt.Key_Space) { if (canPreview && !event.isAutoRepeat) previewPlaying = !previewPlaying; return true; }
        if (Nav.navigates(k, gridKeys.options())) { if (!Nav.chorded(m)) gridKeys.handle(event); return !Nav.chorded(m); }
        if (Nav.bare(m) && verb(k)) return true;
        if (listed && Nav.printable(event.text, m)) { openFilter(event.text); return true; }
        return false;
    }
    Keys.onPressed: event => {
        Island.noteKey();
        if (gridKey(event)) event.accepted = true;
    }

    Item {
        id: head
        x: 22; y: 18
        width: parent.width - 44; height: picker.mode === "wallpapers" ? Math.max(tabs.implicitHeight, guideBtn.height) : 36
        Segmented {
            id: tabs
            downTarget: grid
            anchors.verticalCenter: parent.verticalCenter
            options: [{ id: "themes", label: "Themes" }, { id: "wallpapers", label: "Wallpapers" }, { id: "lock", label: "Lock" }, { id: "live", label: "Live" }, { id: "saver", label: "Screensaver" }]
            current: picker.mode
            onPicked: id => picker.mode = id
        }
        Ui.Button {
            id: guideBtn
            visible: !picker.showPacks
            height: Theme.sp(30); size: Theme.tSub
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            text: picker.guide ? "Done" : "How to add"
            onClicked: picker.guide = !picker.guide
        }
        Ui.Button {
            visible: picker.mode === "wallpapers"
            height: Theme.sp(30); size: Theme.tSub
            anchors { right: picker.showPacks ? parent.right : guideBtn.left; rightMargin: picker.showPacks ? 0 : Theme.s2; verticalCenter: parent.verticalCenter }
            text: picker.showPacks ? "Back to wallpapers" : "Get more"
            onClicked: picker.togglePacks()
        }
        Label {
            visible: !picker.searchOpen && picker.mode !== "wallpapers" && x >= tabs.x + tabs.width + Theme.s2
            anchors { right: guideBtn.left; rightMargin: 14; verticalCenter: parent.verticalCenter }
            text: picker.mode === "saver" ? (Settings.screensaverWhen === "off" ? "Off · Settings → Screensaver"
                    : (Settings.screensaverWhen === "caffeine" ? "With Caffeine on" : "Before the lock") + " · after " + Idle.saverAfterText + " · P to use and show")
                : picker.mode === "lock" ? (picker.lockLoginSplit ? "Separate lock & login" : "Lock & login")
                : picker.mode === "live" ? "Pauses behind windows" : (picker.info.current || "").replace(/-/g, " ")
            size: Theme.tBody; weight: Theme.wMedium; color: Theme.textSecondary
        }
        Rectangle {
            visible: picker.searchOpen && picker.listed
            anchors { right: guideBtn.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
            width: Theme.sp(210); height: Theme.sp(30); radius: Theme.r2
            color: Theme.pill
            border.width: 1; border.color: searchInput.activeFocus ? Theme.accent : Theme.edge(2)
            TextInput {
                id: searchInput
                anchors { fill: parent; leftMargin: Theme.s2; rightMargin: Theme.s2 }
                verticalAlignment: TextInput.AlignVCenter
                color: Theme.textPrimary; selectionColor: Theme.accent; selectedTextColor: Theme.onAccent
                font.family: Theme.fontUi; font.pixelSize: Theme.tSub
                text: picker.searchQuery
                activeFocusOnTab: true
                Accessible.role: Accessible.EditableText
                Accessible.name: "Filter " + picker.mode
                onTextEdited: { Island.noteKey(); picker.searchQuery = text; picker.current = 0; picker.filterPicking = false; }
                Keys.onUpPressed: { Island.noteKey(); picker.filterStep(-1); }
                Keys.onDownPressed: { Island.noteKey(); picker.filterStep(1); }
                Keys.onEscapePressed: { Island.noteKey(); Island.back(); }
                Keys.onReturnPressed: event => { Island.noteKey(); if (!event.isAutoRepeat) picker.apply(picker.current); }
                Keys.onEnterPressed: event => { Island.noteKey(); if (!event.isAutoRepeat) picker.apply(picker.current); }
                Label {
                    visible: !searchInput.text
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Filter " + picker.mode + "…"
                    size: Theme.tSub; color: Theme.textTertiary
                }
            }
        }
        // Loading: the theme's name, in its own shape.
        Skeleton {
            visible: picker.loading && picker.mode === "themes"
            anchors { right: guideBtn.left; rightMargin: 14; verticalCenter: parent.verticalCenter }
            width: 120; height: 12
            phase: picker.sheen
        }
    }

    Flickable {
        id: side
        visible: !picker.showPacks
        anchors { right: parent.right; rightMargin: 22 - Theme.s1; top: parent.top; topMargin: picker.galleryTop; bottom: parent.bottom; bottomMargin: 14 }
        width: 310 + 2 * Theme.s1
        contentHeight: sideCol.height
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        Column {
            id: sideCol
            x: Theme.s1
            width: side.width - 2 * Theme.s1
            Item {
                id: preview
                width: parent.width
                height: big.height + 14 + (previewSkeleton.visible ? Theme.s5 * 2 + Theme.s3 : details.implicitHeight)
                readonly property var it: picker.items[picker.current] || null
                ClippingRectangle {
                    id: big
                    width: parent.width; height: Math.round(width * (Theme.textScale > 1.5 ? 0.36 : 0.5625))
                    radius: Theme.r3
                    color: preview.it && preview.it.bg ? preview.it.bg : Theme.pill
                    ProgressiveImage {
                        id: bigImg
                        anchors.fill: parent
                        thumb: preview.it ? (preview.it.thumb || "") : ""
                        path: preview.it && picker.mode !== "themes" ? (preview.it.path || "") : ""
                        pending: !!preview.it && !!preview.it.thumbPending
                        fallback: !!preview.it && !preview.it.off && !picker.awaitsDownload(preview.it)
                        sourceSize: Qt.size(620, 349)
                        radius: big.radius
                        sheen: picker.sheen
                        showImage: !(picker.mode === "lock" && picker.lockSurface === "lock")
                    }
                    MultiEffect {
                        anchors.fill: parent
                        visible: picker.mode === "lock" && picker.lockSurface === "lock" && bigImg.ready
                        source: bigImg.image
                        blurEnabled: true
                        blur: 0.5
                        blurMax: 24
                        saturation: 0.65
                    }
                    Item {
                        anchors.fill: parent
                        visible: picker.mode === "lock" && !!preview.it
                        readonly property date now: new Date()
                        readonly property string clockText: Qt.formatTime(now, Settings.clock24 ? "HH:mm" : "h:mm")
                        readonly property string topLine: picker.lockSurface === "login"
                            ? (now.getHours() < 5 ? "Up late" : now.getHours() < 12 ? "Good morning" : now.getHours() < 17 ? "Good afternoon" : "Good evening")
                            : Qt.formatDate(now, "dddd, MMMM d")
                        Rectangle {
                            anchors { left: parent.left; right: parent.right; top: parent.top }
                            height: parent.height * 0.48
                            gradient: Gradient {
                                GradientStop { position: 0; color: Theme.cardDrop }
                                GradientStop { position: 1; color: "transparent" }
                            }
                        }
                        Column {
                            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: Theme.s3 }
                            spacing: Theme.s1
                            Label {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: parent.parent.topLine
                                size: Theme.tCaption
                                weight: Theme.wMedium
                                color: Theme.textPrimary
                            }
                            Label {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: parent.parent.clockText
                                size: Theme.textScale > 1.5 ? Theme.tHeadline : Theme.tTitle1
                                weight: Theme.wBold
                                color: Theme.lockTint(Theme.accent)
                            }
                        }
                        Rectangle {
                            visible: picker.lockSurface === "lock" && Theme.textScale <= 1.5
                            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Theme.s3 }
                            width: lockHintLbl.implicitWidth + Theme.s4
                            height: lockHintLbl.implicitHeight + Theme.s2
                            radius: height / 2
                            color: Theme.chip
                            border.width: 1; border.color: Theme.edge(1)
                            Label {
                                id: lockHintLbl
                                anchors.centerIn: parent
                                text: "Press any key to unlock"
                                size: Theme.tCaption
                                color: Theme.textSecondary
                            }
                        }
                        Row {
                            visible: picker.lockSurface === "login" && Theme.textScale <= 1.5
                            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Theme.s3 }
                            spacing: Theme.s2
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Theme.sp(26); height: Theme.sp(26); radius: height / 2
                                color: Theme.pill
                                border.width: 2; border.color: Theme.accent
                                ClippingRectangle {
                                    anchors { fill: parent; margins: 2 }
                                    radius: height / 2
                                    color: "transparent"
                                    Image {
                                        anchors.fill: parent
                                        source: "file://" + picker.home + "/.face"
                                        sourceSize: Qt.size(48, 48)
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        cache: false
                                    }
                                }
                            }
                            Label {
                                anchors.verticalCenter: parent.verticalCenter
                                text: Quickshell.env("USER") || "user"
                                size: Theme.tCaption
                                weight: Theme.wSemibold
                                color: Theme.textPrimary
                            }
                        }
                    }
                    Column {
                        visible: !!preview.it && picker.awaitsDownload(preview.it)
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Theme.s4 }
                        spacing: Theme.s2
                        Icon {
                            visible: Theme.textScale <= 1.25
                            anchors.horizontalCenter: parent.horizontalCenter
                            name: "palette"
                            size: Theme.glyphL
                            color: Theme.textSecondary
                        }
                        Label {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                            text: "Downloads on first use"
                            size: Theme.tSub
                            color: Theme.textSecondary
                        }
                    }
                    // Live: the selected one plays here, muted (the panel's only decoder;
                    // the cards are stills). A short wait so arrowing past doesn't decode each.
                    Loader {
                        id: previewVideo
                        anchors.fill: parent
                        active: picker.visible && picker.previewPath !== "" && previewDwell.ready && picker.previewPlaying
                        source: "../wallpaper/VideoPlayback.qml"
                    }
                    Binding { target: previewVideo.item; property: "mediaPath"; value: picker.previewPath; when: !!previewVideo.item }
                    Binding { target: previewVideo.item; property: "playing"; value: true; when: !!previewVideo.item }
                    // A drawn screensaver (Dusk, Borealis), running small.
                    Loader {
                        anchors.fill: parent
                        active: picker.visible && picker.previewScene !== "" && previewDwell.ready && picker.previewPlaying
                        sourceComponent: picker.previewScene === "borealis" ? borealisPreview : picker.previewScene === "flow" ? flowPreview : duskPreview
                    }
                    Component { id: duskPreview; DuskScene { running: true } }
                    Component { id: borealisPreview; BorealisScene { running: true } }
                    Component { id: flowPreview; FlowScene { running: true } }
                    Row {
                        visible: picker.canPreview || picker.mode === "saver"
                        anchors { right: parent.right; bottom: parent.bottom; margins: 10 }
                        spacing: 6
                        Ui.Button {
                            height: Theme.sp(30); size: Theme.tSub
                            visible: picker.mode === "saver"
                            text: "Use and show"
                            onClicked: picker.previewSaver()
                        }
                        Ui.Button {
                            height: Theme.sp(30); size: Theme.tSub
                            visible: picker.canPreview
                            text: picker.previewPlaying ? "Stop preview" : "Preview"
                            onClicked: picker.previewPlaying = !picker.previewPlaying
                        }
                    }
                    Timer { id: previewDwell; property bool ready: false; interval: 250; onTriggered: ready = true }
                    Connections { target: picker; function onCurrentChanged() { previewDwell.ready = false; previewDwell.restart(); } function onModeChanged() { previewDwell.ready = false; previewDwell.restart(); } }
                    Row {
                        visible: !!preview.it && !!preview.it.off
                        anchors.centerIn: parent
                        spacing: Theme.s2
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "image"; size: Theme.sp(15); color: Theme.textSecondary }
                        Label { anchors.verticalCenter: parent.verticalCenter; text: "Still wallpaper"; size: Theme.tCallout; color: Theme.textSecondary }
                    }
                }
                // Loading: the picture, the name and the palette strip, where they'll be.
                Item {
                    id: previewSkeleton
                    visible: picker.loading && picker.listed
                    width: parent.width
                    Skeleton { width: big.width; height: big.height; radius: big.radius; phase: picker.sheen }
                    Skeleton { y: big.height + 14 + 3; width: 170; height: 16; phase: picker.sheen }
                    Skeleton { y: big.height + 14 + 22 + 6 + 4; width: parent.width; height: 14; radius: 7; phase: picker.sheen }
                }
                Column {
                    id: details
                    visible: !previewSkeleton.visible
                    anchors { top: big.bottom; topMargin: 14; left: parent.left; right: parent.right }
                    spacing: 6
                    Label {
                        width: parent.width
                        wrapMode: picker.mode === "wallpapers" || picker.mode === "lock" ? Text.Wrap : Text.NoWrap
                        maximumLineCount: picker.mode === "wallpapers" || picker.mode === "lock" ? 2 : 1
                        elide: Text.ElideRight
                        text: preview.it ? picker.displayName(preview.it) : ""
                        size: Theme.tTitle3; weight: Theme.wSemibold
                    }
                    // The palette, as one strip: the theme's own colours (its terminal
                    // palette), or the wallpaper's wallbash colours.
                    Item {
                        width: parent.width; height: 22 + palCaption.implicitHeight
                        visible: !!(preview.it && preview.it.palette && preview.it.palette.length)
                        ClippingRectangle {
                            y: 4; width: parent.width; height: 14; radius: 7
                            color: "transparent"
                            Row {
                                anchors.fill: parent
                                Repeater {
                                    model: preview.it && preview.it.palette ? preview.it.palette : []
                                    Rectangle {
                                        required property var modelData
                                        width: parent.width / (preview.it.palette.length || 1); height: parent.height
                                        color: modelData
                                        Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                                    }
                                }
                            }
                        }
                        Label { id: palCaption; y: 22; text: picker.mode === "themes" ? "Theme palette" : "Wallpaper colors"; size: Theme.tFootnote; color: Theme.textTertiary }
                    }
                    Column {
                        visible: !!preview.it && !picker.needsRender
                        width: parent.width
                        spacing: Theme.s2
                        Ui.Button {
                            id: applyBtn
                            readonly property bool inUse: picker.isItemCurrent(preview.it)
                            width: parent.width
                            kind: inUse ? "secondary" : "primary"
                            enabled: !inUse && !applicator.running
                            elideText: true
                            icon: inUse ? "check" : ""
                            text: picker.applyLabel(preview.it)
                            onClicked: picker.apply(picker.current)
                        }
                        Ui.Button {
                            visible: picker.mode === "lock" && !!preview.it
                            width: parent.width
                            height: Theme.sp(30); size: Theme.tSub
                            kind: "quiet"
                            elideText: true
                            text: "Open preview"
                            onClicked: picker.previewLockOrLogin()
                        }
                        Row {
                            visible: picker.mode === "wallpapers" && Settings.wallDayNight && !!preview.it && !!preview.it.path
                            width: parent.width
                            spacing: Theme.s2
                            Repeater {
                                model: ["day", "night"]
                                Ui.Button {
                                    required property string modelData
                                    readonly property bool paired: !!preview.it && picker.dayNightPair[modelData] === preview.it.path
                                    width: (parent.width - parent.spacing) / 2
                                    height: Theme.sp(30); size: Theme.tSub
                                    elideText: true
                                    enabled: !pairer.running
                                    icon: modelData === "day" ? "sun" : "moon"
                                    text: modelData === "day" ? (paired ? "Day ✓" : Theme.textScale >= 1.5 ? "Day" : "Set day") : (paired ? "Night ✓" : Theme.textScale >= 1.5 ? "Night" : "Set night")
                                    onClicked: picker.pairWall(modelData)
                                }
                            }
                        }
                    }
                    Row {
                        id: applyLine
                        readonly property bool busy: applicator.running
                        readonly property string words: busy ? (picker.applyingName ? "Applying " + picker.applyingName.replace(/-/g, " ") + "…" : "Updating colors…") : picker.applyError !== "" ? picker.applyError : picker.applyNote
                        visible: words !== ""
                        spacing: 6
                        Accessible.role: Accessible.StatusBar
                        Accessible.name: words
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: applyLine.busy ? "spinner" : picker.applyError !== "" ? "warning" : "check"
                            size: Theme.sp(Theme.tCallout)
                            color: picker.applyError !== "" && !applyLine.busy ? Theme.orange : applyLine.busy ? Theme.textSecondary : Theme.green
                            RotationAnimation on rotation { running: applyLine.busy && !Theme.reduceMotion; loops: Animation.Infinite; from: 0; to: 360; duration: Theme.spinMs }
                            onVisibleChanged: rotation = 0
                        }
                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, preview.width - 24)
                            wrapMode: Text.Wrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                            text: applyLine.words
                            size: Theme.tSub
                            color: picker.applyError !== "" && !applyLine.busy ? Theme.orange : Theme.textSecondary
                        }
                    }
                    Label {
                        width: parent.width
                        wrapMode: Text.Wrap
                        visible: picker.needsRender
                        text: KoiRender.state === "failed" ? (KoiRender.message || "The pond couldn’t be rendered.") : KoiRender.state === "rendering"
                            ? (KoiRender.progress > 0 ? "Rendering · " + KoiRender.progress + "%" : "Preparing the pond…")
                            : "Render a video loop for the wallpaper and a night version for the screensaver."
                        size: Theme.tSub
                        color: KoiRender.state === "failed" ? Theme.orange : Theme.textSecondary
                        Accessible.role: Accessible.StatusBar
                    }
                    Ui.Button {
                        visible: picker.needsRender && KoiRender.state !== "rendering"
                        text: KoiRender.state === "failed" ? "Retry render" : "Render loop"
                        onClicked: { picker.touched = true; KoiRender.start(); }
                    }
                    Label {
                        visible: text !== "" && !picker.needsRender && !applyLine.visible
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: {
                            const inUse = picker.isItemCurrent(preview.it);
                            if (picker.pondSelected) return inUse ? "Video loop in use" : "Video loop · ↵ to play";
                            if (preview.it && preview.it.interactive) return inUse ? "Active on " + picker.pondOutput + " · click clear desktop to splash" : "Interactive WebGL pond on " + picker.pondOutput + " · ↵ to start";
                            if (picker.mode === "lock") {
                                if (inUse) {
                                    if (preview.it && preview.it.follow) return picker.lockTarget === "login" ? "Matches your lock screen" : "Matches your desktop wallpaper";
                                    if (picker.lockLoginSplit) return picker.lockTarget === "login" ? "Login screen only" : "Lock screen only";
                                    return "";
                                }
                                if (preview.it && preview.it.follow) return picker.lockTarget === "login" ? "Match your lock screen wallpaper" : "Match your desktop wallpaper";
                                return preview.it && preview.it.themeLock ? "Theme's calm lock frame" : "";
                            }
                            return "";
                        }
                        size: Theme.tSub
                        color: Theme.textSecondary
                    }
                    Label { visible: picker.mode === "live" && !picker.pondSelected && !(preview.it && preview.it.interactive); width: parent.width; wrapMode: Text.Wrap; text: "Add a clip: kuwai wall add FILE.mp4 \"name\""; size: Theme.tFootnote; color: Theme.textTertiary }
                    Label { visible: picker.mode === "saver"; width: parent.width; wrapMode: Text.Wrap; text: "Add a clip: kuwai saver add FILE.mp4"; size: Theme.tFootnote; color: Theme.textTertiary }
                }
            }
            Item {
                width: 1
                height: Math.max(Theme.s3, side.height - preview.height - (controls.visible ? controls.implicitHeight : 0))
            }
            Column {
                id: controls
                visible: picker.listed || (picker.mode === "live" && picker.liveDisplays.length > 0)
                width: parent.width
                spacing: Theme.s2
                Column {
                    visible: picker.mode === "lock"
                    width: parent.width
                    spacing: Theme.s1
                    Label {
                        visible: Theme.textScale <= 1.5
                        width: parent.width
                        elide: Text.ElideRight
                        text: "Apply to"
                        size: Theme.tSub; weight: Theme.wMedium; color: Theme.textSecondary
                    }
                    Segmented {
                        width: parent.width
                        options: [{ id: "both", label: "Lock & login" }, { id: "lock", label: "Lock" }, { id: "login", label: "Login" }]
                        current: picker.lockTarget
                        onPicked: id => picker.lockTarget = id
                    }
                }
                Column {
                    visible: picker.mode === "live"
                    width: parent.width
                    spacing: Theme.s1
                    Label {
                        visible: Theme.textScale <= 1.5
                        width: parent.width
                        elide: Text.ElideRight
                        text: "Play on"
                        size: Theme.tSub; weight: Theme.wMedium; color: Theme.textSecondary
                    }
                    Segmented {
                        width: parent.width
                        options: [{ id: "", label: "All displays" }].concat(picker.liveDisplays.map(name => ({ id: name, label: name })))
                            .concat(picker.liveOutput && !picker.liveDisplays.includes(picker.liveOutput) ? [{ id: picker.liveOutput, label: picker.liveOutput + " (offline)" }] : [])
                        current: picker.liveOutput
                        onPicked: output => picker.liveOutput = output
                    }
                }
                Item {
                    visible: picker.mode === "wallpapers" && (picker.wallTargets.length > 1 || picker.wallTarget !== "")
                    width: parent.width
                    height: targetBtn.height
                    Label {
                        id: targetLbl
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        text: "Apply to"
                        size: Theme.tSub; weight: Theme.wMedium; color: Theme.textSecondary
                    }
                    Ui.Button {
                        id: targetBtn
                        anchors { left: targetLbl.right; leftMargin: Theme.s2; right: parent.right; verticalCenter: parent.verticalCenter }
                        height: Theme.sp(30); size: Theme.tSub
                        elideText: true
                        icon: "monitor"
                        text: picker.wallTarget && !picker.wallTargetInfo ? picker.wallTarget + " (offline)" : picker.screenShort(picker.wallTargetInfo)
                        onClicked: picker.openTargets()
                    }
                    Ui.ContextMenu {
                        id: targetMenu
                        target: targetBtn
                        bounds: picker
                        title: "Apply to"
                        items: picker.targetEntries
                    }
                }
                Item {
                    visible: picker.mode === "wallpapers"
                    width: parent.width
                    height: Math.max(dayNightLbl.implicitHeight, dayNightToggle.height)
                    Label {
                        id: dayNightLbl
                        anchors { left: parent.left; right: dayNightToggle.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                        elide: Text.ElideRight
                        text: "Day/night"
                        size: Theme.tSub; weight: Theme.wMedium; color: Theme.textSecondary
                    }
                    Toggle {
                        id: dayNightToggle
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        label: "Day and night wallpapers"
                        on: Settings.wallDayNight
                        onToggled: Settings.set("wallDayNight", !Settings.wallDayNight)
                    }
                }
                Label { visible: picker.listed && picker.mode !== "lock"; text: "Colors"; size: Theme.tSub; weight: Theme.wMedium; color: Theme.textSecondary }
                Segmented {
                    visible: picker.listed && picker.mode !== "lock"
                    width: parent.width
                    options: [{ id: "theme", label: "Theme" }, { id: "auto", label: "Wallpaper" }, { id: "dark", label: "Dark" }, { id: "light", label: "Light" }]
                    current: picker.colorMode
                    onPicked: id => picker.setColorMode(id)
                }
            }
        }
    }
    ScrollFade { flickable: side; active: !picker.showPacks }
    ScrollHint { flickable: side; inside: true }

    // Loading (only the first open ever, or with no listing kept): cards in
    // the real ones' cells, so nothing moves when they arrive; the field
    // fades out as they come in. Gone (not hidden) once loaded: nothing of
    // it runs after.
    Item {
        id: cardsSkeleton
        x: grid.x; y: grid.y
        width: grid.width; height: grid.height
        clip: true
        opacity: (picker.loading && picker.listed) || (picker.mode === "live" && !picker.liveListed) ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { enabled: picker.settled; NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        Accessible.role: Accessible.Animation
        Accessible.name: picker.mode === "wallpapers" ? "Loading wallpapers" : picker.mode === "live" ? "Loading live wallpapers" : "Loading themes"
        Loader {
            active: cardsSkeleton.visible
            sourceComponent: Grid {
                columns: picker.cols
                Repeater {
                    model: picker.cols * Math.ceil(grid.height / Math.max(1, grid.cellHeight))
                    Item {
                        width: grid.cellWidth; height: grid.cellHeight
                        Skeleton {
                            id: shotSk
                            x: 6; y: 6
                            width: parent.width - 12
                            height: Math.round(width * 0.5625)
                            radius: Theme.r2
                            phase: picker.sheen
                        }
                        Skeleton { x: 8; y: shotSk.y + shotSk.height + 8 + 3; width: Math.round(shotSk.width * 0.55); height: 10; phase: picker.sheen }
                    }
                }
            }
        }
    }
    // Empty: listed, and nothing there.
    Column {
        visible: !picker.showPacks && !picker.loading && picker.listed && picker.items.length === 0
        anchors.centerIn: grid
        width: grid.width - 40
        spacing: 6
        Label {
            width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
            // Themes and their wallpapers are HyDE's (kuwai-themes says when it isn't installed).
            text: picker.info.hyde === false ? "Themes and wallpapers come from HyDE, which isn't installed"
                : picker.mode === "themes" ? "No themes found" : picker.useLook ? "No wallpapers yet" : "This theme has no wallpapers of its own"
            size: Theme.tSub; weight: Theme.wSemibold; color: Theme.textSecondary
        }
        Label {
            width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
            text: picker.info.hyde === false ? "Live wallpapers and screensavers (their tabs) work without it." : "How to add (top right, or ?) shows where they go."
            size: Theme.tFootnote; color: Theme.textTertiary
        }
    }

    // More that way: the rows fade, and a thumb shows while it scrolls.

    ScrollFade { flickable: grid; active: !picker.showPacks }

    ScrollHint { flickable: grid; inside: true }

    GridView {
        id: grid
        visible: !picker.showPacks
        x: 16; y: picker.galleryTop
        width: parent.width - 32 - 330
        height: parent.height - y - (themeHints.visible ? themeHints.height + Theme.s5 : Theme.s4)
        cellWidth: Math.floor(width / picker.cols)
        cellHeight: Math.round(cellWidth * 0.5625) + Theme.sp(40)
        opacity: picker.loading && picker.listed ? 0 : 1
        Behavior on opacity { enabled: picker.settled; NumberAnimation { duration: Theme.microMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        clip: true
        bottomMargin: Theme.s2
        boundsBehavior: Flickable.StopAtBounds
        model: picker.items
        cacheBuffer: 400
        focus: true
        highlightFollowsCurrentItem: false
        onCountChanged: if (currentIndex !== picker.current) currentIndex = picker.current
        Component.onCompleted: picker.cards = grid
        activeFocusOnTab: picker.items.length > 0
        keyNavigationEnabled: false
        Accessible.role: Accessible.List
        Accessible.name: ({ themes: "Themes", wallpapers: "Wallpapers", lock: "Lock screens", live: "Live wallpapers", saver: "Screensavers" })[picker.mode] || "Themes"
        Accessible.description: picker.items[picker.current] ? String(picker.items[picker.current].label || picker.items[picker.current].name || "") : ""

        delegate: Item {
            id: card
            required property var modelData
            required property int index
            readonly property bool on: index === picker.current
            readonly property bool isCurrent: picker.isItemCurrent(modelData)
            readonly property string applied: picker.mode === "lock" ? picker.lockBadge(modelData)
                : isCurrent ? "In use" : picker.mode === "wallpapers" && !picker.wallTarget && modelData.path
                ? Object.keys(picker.info.screenWallpapers || {}).filter(s => picker.info.screenWallpapers[s] === modelData.path).join(", ") : ""
            width: grid.cellWidth; height: grid.cellHeight
            Accessible.role: Accessible.ListItem
            Accessible.name: picker.displayName(card.modelData)
            Accessible.selected: card.on
            Accessible.description: card.applied
            FocusRing { focusOf: grid; cursor: picker.filterPicking && card.on; visible: shown && card.on; anchors.fill: shot; cornerRadius: shot.radius }

            ClippingRectangle {
                id: shot
                x: 6; y: 6
                width: parent.width - 12
                height: Math.round(width * 0.5625)
                radius: Theme.r2
                color: card.modelData.bg || Theme.pill
                Icon {
                    visible: !!card.modelData.off
                    anchors.centerIn: parent
                    color: Theme.textTertiary
                    name: "image"
                    size: Theme.glyphL
                }
                Column {
                    visible: !card.modelData.off && picker.awaitsDownload(card.modelData)
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Theme.s2; verticalCenterOffset: -2 }
                    spacing: Theme.s1
                    Icon {
                        visible: Theme.textScale <= 1.25
                        anchors.horizontalCenter: parent.horizontalCenter
                        name: "palette"
                        size: Theme.glyphS
                        color: Theme.textSecondary
                    }
                    Label {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        text: "Downloads on first use"
                        size: Theme.tCaption
                        color: Theme.textSecondary
                    }
                }
                ProgressiveImage {
                    anchors.fill: parent
                    visible: !card.modelData.off
                    thumb: card.modelData.thumb || ""
                    path: picker.mode === "themes" ? "" : (card.modelData.path || "")
                    pending: !!card.modelData.thumbPending || (picker.mode === "live" && !card.modelData.thumb)
                    fallback: !picker.awaitsDownload(card.modelData)
                    sourceSize: Qt.size(360, 202)
                    radius: Theme.r2
                    sheen: picker.sheen
                }
                Rectangle {
                    visible: !!card.modelData.follow && !!card.modelData.followLabel
                    anchors { left: parent.left; bottom: parent.bottom; margins: Theme.s2 }
                    width: followBadgeLbl.implicitWidth + Theme.s3
                    height: followBadgeLbl.implicitHeight + Theme.s1
                    radius: height / 2
                    color: Qt.alpha(Theme.glassBlack, 0.78)
                    border.width: 1; border.color: Theme.edge(1)
                    Label {
                        id: followBadgeLbl
                        anchors.centerIn: parent
                        text: card.modelData.followLabel || ""
                        size: Theme.tCaption; weight: Theme.wMedium
                        color: Theme.textPrimary
                    }
                }
                Rectangle {
                    visible: !!card.modelData.interactive || (!!card.modelData.pond && KoiRender.state !== "rendering")
                    anchors { left: parent.left; bottom: parent.bottom; margins: Theme.s2 }
                    width: pondBadgeLbl.implicitWidth + Theme.s3
                    height: pondBadgeLbl.implicitHeight + Theme.s1
                    radius: height / 2
                    color: Qt.alpha(Theme.glassBlack, 0.76)
                    border.width: 1
                    border.color: card.modelData.interactive ? Qt.alpha(Theme.accent, 0.65) : Theme.edge(1)
                    Label {
                        id: pondBadgeLbl
                        anchors.centerIn: parent
                        text: card.modelData.interactive ? "Interactive" : "Video"
                        size: Theme.tCaption; weight: Theme.wMedium
                        color: card.modelData.interactive ? Theme.accent : Theme.textSecondary
                    }
                }
                Ui.LevelBar {
                    visible: !!card.modelData.pond && KoiRender.state === "rendering"
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Theme.s2 }
                    value: KoiRender.progress / 100
                    trackColor: Theme.chip
                    Accessible.name: "Pond render progress"
                }
                Row {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: 5
                    visible: !!(card.modelData.palette && card.modelData.palette.length)
                    Repeater {
                        model: card.modelData.palette || []
                        Rectangle { required property var modelData; width: shot.width / card.modelData.palette.length; height: 5; color: modelData }
                    }
                }
                scale: cardArea.pressed ? Theme.pressScale : 1
                Behavior on scale { NumberAnimation { duration: cardArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            }
            // Selection ring (keyboard / pointer) and the current one's check.
            Rectangle {
                x: shot.x - 3; y: shot.y - 3
                width: shot.width + 6; height: shot.height + 6
                radius: 15
                color: "transparent"
                border.width: card.on ? 2 : cardArea.containsMouse ? 1 : 0
                border.color: card.on ? Theme.accent : Theme.edge(3)
            }
            Rectangle {
                visible: applicator.running && picker.applyingName === card.modelData.name && !card.isCurrent
                anchors { right: shot.right; top: shot.top; margins: 8 }
                width: 22; height: 22; radius: 11
                color: Theme.chip
                Icon {
                    id: spinGlyph
                    anchors.centerIn: parent; name: "spinner"; size: Theme.sp(Theme.tBody); color: Theme.textPrimary
                    // By id: `parent` went null while a closing panel tore the cards down (81 warnings a close).
                    RotationAnimation on rotation { running: spinGlyph.visible && !Theme.reduceMotion; loops: Animation.Infinite; from: 0; to: 360; duration: Theme.spinMs }
                }
            }
            Rectangle {
                readonly property string phase: picker.dayNightOf(card.modelData)
                visible: phase !== ""
                anchors { left: shot.left; top: shot.top; margins: Theme.s2 }
                width: height; height: Theme.sp(22); radius: height / 2
                color: Qt.alpha(Theme.glassBlack, 0.76)
                border.width: 1; border.color: Theme.edge(1)
                Accessible.role: Accessible.StaticText
                Accessible.name: phase === "day" ? "Day picture" : "Night picture"
                Icon { anchors.centerIn: parent; name: parent.phase === "day" ? "sun" : "moon"; size: Theme.sp(Theme.tCaption); color: Theme.textPrimary }
            }
            Rectangle {
                visible: picker.mode === "lock" && !!card.modelData.themeLock
                anchors { left: shot.left; bottom: shot.bottom; margins: Theme.s2 }
                width: Math.min(shot.width - Theme.s4, themeTag.implicitWidth + Theme.s4)
                height: Theme.sp(22); radius: height / 2
                color: Qt.alpha(Theme.glassBlack, 0.76)
                border.width: 1; border.color: Theme.edge(1)
                Accessible.role: Accessible.StaticText
                Accessible.name: "Paired with the current theme"
                Label {
                    id: themeTag
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, Math.max(0, parent.width - Theme.s4))
                    text: "Theme"; size: Theme.tCaption; weight: Theme.wMedium
                    color: Theme.textPrimary; elide: Text.ElideRight
                }
            }
            Rectangle {
                visible: card.applied !== ""
                anchors { right: shot.right; top: shot.top; margins: Theme.s2 }
                width: Math.min(shot.width - Theme.s4, appliedLabel.implicitWidth + Theme.s4)
                height: appliedLabel.implicitHeight + Theme.s2; radius: height / 2
                color: Theme.accent
                Label {
                    id: appliedLabel
                    anchors.centerIn: parent
                    width: Math.max(0, parent.width - Theme.s4)
                    text: card.applied; size: Theme.tCaption; weight: Theme.wSemibold
                    color: Theme.onAccent; elide: Text.ElideRight
                }
            }
            Row {
                anchors { left: shot.left; leftMargin: 2; top: shot.bottom; topMargin: 8 }
                width: shot.width
                spacing: 6
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - (picker.mode === "themes" ? Theme.sp(30) : 0)
                    wrapMode: picker.mode === "wallpapers" || picker.mode === "lock" ? Text.Wrap : Text.NoWrap
                    maximumLineCount: picker.mode === "wallpapers" || picker.mode === "lock" ? 2 : 1
                    elide: Text.ElideRight
                    text: picker.displayName(card.modelData)
                    size: Theme.tSub; weight: card.on ? Theme.wMedium : Theme.wRegular
                    color: card.on ? Theme.textPrimary : Theme.textSecondary
                }
                Item {
                    visible: picker.mode === "themes"
                    anchors.verticalCenter: parent.verticalCenter
                    width: 24; height: 24
                    Icon {
                        anchors.centerIn: parent
                        name: "star"
                        style: picker.favs.includes(card.modelData.name) ? "fill" : "auto"
                        size: Theme.sp(Theme.tSub)
                        color: picker.favs.includes(card.modelData.name) ? Theme.yellow : (card.on ? Theme.textTertiary : "transparent")
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: picker.toggleFav(card.index)
                        Accessible.role: Accessible.CheckBox
                        Accessible.name: "Favourite " + card.modelData.name.replace(/-/g, " ")
                        Accessible.checkable: true
                        Accessible.checked: picker.favs.includes(card.modelData.name)
                        Accessible.onPressAction: picker.toggleFav(card.index)
                        Accessible.onToggleAction: picker.toggleFav(card.index)
                    }
                }
            }
            MouseArea {
                id: cardArea
                anchors.fill: shot
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { picker.touched = true; picker.current = card.index; }
                onDoubleClicked: { picker.touched = true; picker.current = card.index; if (!card.modelData.pond || card.modelData.path) picker.apply(card.index); }
                Accessible.role: Accessible.ListItem
                Accessible.name: picker.displayName(card.modelData)
                Accessible.selected: card.on
                Accessible.onPressAction: picker.apply(card.index)
            }
        }
    }

    Row {
        id: themeHints
        anchors { left: parent.left; leftMargin: 22; bottom: parent.bottom; bottomMargin: 14 }
        visible: !picker.showPacks && picker.items.length > 0 && Theme.textScale <= 1.5 && x + width <= side.x - Theme.s2
        spacing: 14
        Repeater {
            // The keys that work on this tab. (It said "⇥ Themes" on Live, where
            // Tab goes to Screensaver; nothing after ⇥ on Screensaver; and
            // "F Favourite" on every tab, though only themes have favourites.)
            model: [["← → ↑ ↓", "Choose"], ...((picker.needsRender && KoiRender.state === "rendering") ? [] : [["↵", picker.needsRender ? "Render" : picker.mode === "saver" ? "Use" : "Apply"]]),
                    ["Ctrl+Tab", ({ themes: "Wallpapers", wallpapers: "Lock", lock: "Live", live: "Screensaver", saver: "Themes" })[picker.mode]]]
                .concat(picker.canPreview ? [["space", picker.previewPlaying ? "Stop preview" : "Preview"]] : [])
                .concat(picker.mode === "saver" ? [["P", "Use and show"]] : [])
                .concat(picker.mode === "lock" ? [["space", "Open preview"]] : [])
                .concat(picker.mode === "themes" ? [["F", "Favourite"]] : [])
                .concat(picker.mode === "wallpapers" ? [["G", "Get more"]] : [])
                .concat(picker.mode === "wallpapers" && (picker.wallTargets.length > 1 || picker.wallTarget) ? [["S", picker.wallTarget || "All screens"]] : [])
            Row {
                required property var modelData
                spacing: 6
                KeyCap { anchors.verticalCenter: parent.verticalCenter; text: parent.modelData[0] }
                Label { anchors.verticalCenter: parent.verticalCenter; text: parent.modelData[1]; size: Theme.tFootnote; color: Theme.textTertiary }
            }
        }
    }

    Loader {
        id: packLoader
        anchors { fill: parent; leftMargin: Theme.s4; rightMargin: Theme.s4; topMargin: head.y + head.height + Theme.s3 }
        active: picker.showPacks
        sourceComponent: WallpaperPacksView {
            packs: WallpaperPacks.catalog
            state: WallpaperPacks.catalogState
            activePack: WallpaperPacks.activePack
            failedPack: WallpaperPacks.failedPack
            done: WallpaperPacks.done
            total: WallpaperPacks.total
            onDownload: pack => WallpaperPacks.download(pack)
            onRefresh: WallpaperPacks.refresh()
        }
    }

    // ── The guide sheet, over the preview column ─────────────────────────
    Rectangle {
        id: guideSheet
        x: side.x - Theme.s1; y: 58
        width: side.width + Theme.s2
        height: Math.min(parent.height - y - 14, gcol.implicitHeight + 32)
        radius: Theme.r3
        color: Qt.rgba(0.07, 0.07, 0.08, 0.98)
        border.width: 1; border.color: Theme.edge(1)
        z: 10
        visible: opacity > 0.01
        opacity: picker.guide ? 1 : 0
        transform: Translate { y: picker.guide || Theme.reduceMotion ? 0 : 8; Behavior on y { NumberAnimation { duration: picker.guide ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } } }
        Behavior on opacity { NumberAnimation { duration: picker.guide ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        MouseArea { anchors.fill: parent }   // keeps clicks off the grid behind

        Column {
            id: gcol
            x: 16; y: 16
            width: parent.width - 32
            spacing: 12
            Label { text: picker.guideNow.title; size: Theme.tTitle3; weight: Theme.wSemibold }
            Repeater {
                model: picker.guideNow.steps
                Row {
                    required property var modelData
                    required property int index
                    width: gcol.width
                    spacing: 10
                    Rectangle {
                        width: 20; height: 20; radius: 10
                        color: Theme.wash(2)
                        Label { anchors.centerIn: parent; text: String(index + 1); size: Theme.tCaption; weight: Theme.wSemibold; color: Theme.textSecondary }
                    }
                    Label { width: gcol.width - 30; wrapMode: Text.Wrap; text: modelData; size: Theme.tBody; color: Theme.textPrimary; lineHeight: 1.3 }
                }
            }
            // The command: click to copy.
            Rectangle {
                width: gcol.width
                height: cmdText.implicitHeight + 20
                radius: Theme.r2
                color: cmdArea.containsMouse ? Theme.tileHover : Theme.tileRest
                Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                Label {
                    id: cmdText
                    x: 12; y: 10
                    width: parent.width - 24
                    wrapMode: Text.WrapAnywhere
                    text: picker.guideNow.cmd
                    size: Theme.tSub
                    font.family: Theme.fontMono
                    color: Theme.textPrimary
                }
                MouseArea { id: cmdArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: picker.copyCmd(picker.guideNow.cmd) }
                activeFocusOnTab: true
                Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { picker.copyCmd(picker.guideNow.cmd); e.accepted = true; } }
                FocusRing {}
                Accessible.role: Accessible.Button
                Accessible.name: picker.copied === picker.guideNow.cmd ? "Copied" : "Copy the command"
                Accessible.description: picker.guideNow.cmd
                Accessible.onPressAction: picker.copyCmd(picker.guideNow.cmd)
            }
            Label {
                text: picker.copied === picker.guideNow.cmd ? "Copied: paste it in a terminal" : "Click or press ↵ on the command to copy it"
                size: Theme.tFootnote
                color: picker.copied === picker.guideNow.cmd ? Theme.green : Theme.textTertiary
            }
            Label { width: gcol.width; wrapMode: Text.Wrap; text: picker.guideNow.worth; size: Theme.tSub; color: Theme.textSecondary }
            Row {
                spacing: 8
                Ui.Button { height: Theme.sp(30); size: Theme.tSub; text: "Open folder"; onClicked: Apps.open(picker.guideNow.folder) }
                Ui.Button { height: Theme.sp(30); size: Theme.tSub; text: "Full guide"; onClicked: Apps.open(Paths.root + "/docs/manual/looks.md") }
            }
        }
    }
}
