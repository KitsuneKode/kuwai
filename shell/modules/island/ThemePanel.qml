import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.components
import qs.services
import qs.components.ui as Ui
import "../../services/keynav.mjs" as Nav
import "../../services/readline.mjs" as Readline
import "../../services/drawnWalls.mjs" as Drawn

FocusScope {
    id: picker
    focus: true
    readonly property bool holdOpen: true
    implicitWidth: Theme.panelXL
    readonly property real galleryH: Math.min(Theme.panelMaxH, 66 + 3 * (Math.round(Math.floor((Theme.panelXL - 32 - 330) / 4) * 0.5625) + 40)
        + 40 + (Theme.textScale > 1.5 ? 80 : Theme.textScale > 1.1 ? 30 : 0) + (mode === "wallpapers" ? Theme.sp(Theme.s5 * 2) : 0))
    implicitHeight: showPacks && packLoader.item ? Math.max(galleryH, packLoader.y + packLoader.item.implicitHeight + Theme.s4) : Math.max(galleryH, Math.min(Theme.panelMaxH, galleryTop + sideNeeds + side.anchors.bottomMargin))
    property real sideNeeds: 0

    property bool previewPlaying: false
    onCurrentChanged: { previewPlaying = false; if (grid.currentIndex !== current) grid.currentIndex = current; }
    property string mode: Island.themeMode || "themes"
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
            if (it.drawn) return active.length > 0 && active.every(output => Drawn.isDrawnOn(LiveWallState.forOutput(output), it.drawn));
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
    property var live: []
    readonly property var pondClip: live.slice().reverse().find(c => c.name === "koipond-natural-7")
    readonly property var pondCard: Object.assign({}, pondClip || {}, {
        name: "Koi pond", pond: true, thumb: (pondClip || {}).thumb || Quickshell.shellDir + "/assets/screensaver/koipond.jpg"
    })
    readonly property bool pondSelected: mode === "live" && !!onIt && !!onIt.pond
    readonly property bool needsRender: pondSelected && !onIt.path
    readonly property var interactiveCard: ({ name: "Interactive pond", interactive: true, thumb: Quickshell.shellDir + "/assets/screensaver/koipond.jpg" })
    readonly property var drawnCards: Drawn.cards(Quickshell.shellDir + "/assets/livewall")
    property bool drawnStill: Theme.reduceMotion
    readonly property bool drawnSelected: mode === "live" && !!onIt && !!onIt.drawn
    readonly property var liveItems: [{ name: "Off", path: "", thumb: "", off: true }].concat(drawnCards, [pondCard, interactiveCard]).concat(live.filter(c => c !== pondClip && !internalRender(c.name)))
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
        return [{ name: "Dusk", style: "dusk", thumb: Quickshell.shellDir + "/assets/screensaver/dusk.jpg", current: st === "dusk" },
                { name: "Borealis", style: "borealis", thumb: Quickshell.shellDir + "/assets/screensaver/borealis.jpg", current: st === "borealis" },
                { name: "Flow", style: "flow", thumb: Quickshell.shellDir + "/assets/screensaver/flow.jpg", current: st === "flow" }]
            .concat(clips.filter(c => !internalRender(c)).map(c => ({ name: clipName(c), style: "night", clip: c, thumb: saverDir + "/" + c + ".jpg", current: st === "night" && clip === c })))
            .concat([{ name: "Live wallpaper", style: "live", thumb: liveThumb, current: st === "live" },
                     { name: "Still wallpaper", style: "still", thumb: Hyde.wallpaper, current: st === "still" },
                     { name: "Photos", style: "photos", thumb: Quickshell.shellDir + "/assets/screensaver/photos.jpg", current: st === "photos" }]);
    }
    readonly property var onIt: items[current] || null
    function awaitsDownload(it) { return !!it && mode === "themes" && !it.thumb && !it.thumbPending; }
    readonly property string previewPath: !onIt ? "" : mode === "live" ? (onIt.path || "")
        : mode !== "saver" ? "" : onIt.clip ? saverDir + "/" + onIt.clip + ".mp4"
        : onIt.style === "live" ? ((live.find(x => x.current) || {}).path || "") : ""
    readonly property string previewScene: mode === "saver" && onIt && (onIt.style === "dusk" || onIt.style === "borealis" || onIt.style === "flow") ? onIt.style : ""
    readonly property bool canPreview: previewPath !== "" || previewScene !== ""
    function previewSaver() {
        if (mode === "saver") apply(current);
        Island.close();
        Quickshell.execDetached(["sh", "-c", 'sleep 0.35; exec "$1" screensaver start', "saver", Paths.bin + "/kuwai"]);
    }

    property bool guide: false
    onGuideChanged: guide ? Island.pushLayer("themes-guide", "Themes", () => { picker.guide = false; }) : Island.popLayer("themes-guide")
    Component.onDestruction: { Island.popLayer("themes-filter"); Island.popLayer("themes-packs"); Island.popLayer("themes-guide"); }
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
            worth: "A dark, calm upper center keeps the clock crisp without shading." } : { title: "Lock & login wallpaper",
            steps: ["Pick “Follow desktop” or any wallpaper for the lock and login screens.", "Toggle Lock screen / Login screen under the preview to check clock contrast.", "Press Space (or Open preview) to open a safe full-window preview · Esc closes."],
            cmd: "kuwai-look lockwall ~/Pictures/lock-frame.jpg",
            folder: home + "/Pictures/wallpapers",
            worth: "A dark, calm upper center keeps the clock crisp without shading." },
        live: { title: "Add a live wallpaper",
            steps: ["Any video works (MP4/WebM); slow and dark looks best.", "kuwai makes it loop without a seam and sizes it for your screens.", "Wallpaper Engine videos: run kuwai wall import. It finds them in Steam."],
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
    readonly property bool applying: applicator.running
    readonly property bool pairing: pairer.running
    readonly property var targetMenu: side.menu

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
    property bool favsOnly: false
    readonly property bool bare: mode === "themes" && listed && !loading && baseItems.length === 0
    readonly property var items: {
        const q = searchQuery.trim().toLowerCase();
        const base = favsOnly && mode === "themes" ? baseItems.filter(it => favs.includes(it.name)) : baseItems;
        if (!q || !listed) return base;
        return base.filter(it => String(it.name || "").replace(/-/g, " ").toLowerCase().includes(q));
    }
    property int current: 0
    property string pickedMode: ""
    property string sentMode: ""
    readonly property string colorMode: pickedMode || (info.modes || ["theme", "auto", "dark", "light"])[info.mode || 0]
    function setColorMode(id) {
        if (id === colorMode || applicator.running && !sentMode) return;
        pickedMode = id;
        if (!applicator.running) sendMode(id);
    }
    function sendMode(id) {
        sentMode = id;
        applyError = "";
        applicator.command = useLook ? [bin, "mode", id] : [bin, "colormode", id, "--wait"];
        applicator.running = true;
        relist.restart();
    }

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
    property bool settled: false
    property bool touched: false
    function took(listing) {
        const was = items[current];
        info = listing;
        if (!applicator.running) pickedMode = "";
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
                else picker.loading = false;
            }
        }
    }
    property real sheen: 0
    NumberAnimation on sheen {
        running: (picker.loading || picker.liveWaiting || (picker.listed && picker.thumbsPending)) && picker.visible && !Theme.reduceMotion
        from: 0; to: 1
        duration: Theme.shimmerMs
        loops: Animation.Infinite
    }
    readonly property bool listed: mode === "themes" || mode === "wallpapers" || mode === "lock"
    onModeChanged: { touched = false; favsOnly = false; searchOpen = false; searchQuery = ""; showPacks = false; previewPlaying = false; current = Math.max(0, items.findIndex(x => isItemCurrent(x))); grid.positionViewAtIndex(current, GridView.Center); }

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
            if (it.interactive || it.drawn || liveOutput) {
                if (it.interactive && !pondOutput) return;
                applyingName = it.name;
                applyingLive = true;
                const command = [Paths.bin + "/kuwai-wall"];
                if (it.interactive) command.push("pond", pondOutput, pondClip ? pondClip.path : "");
                else if (it.drawn) command.push("draw", it.drawn, ...(liveOutput ? ["--output", liveOutput] : []));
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
        WallFx.playWallpaper(it.path, wallTarget);
        relist.restart();
        Island.close();
    }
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
            const next = code === 0 && picker.sentMode && picker.pickedMode !== picker.sentMode ? picker.pickedMode : "";
            picker.sentMode = "";
            if (next) { Qt.callLater(picker.sendMode, next); return; }
            if (code === 0) {
                picker.applyError = "";
                picker.said(nice ? nice + " applied" : "Colors updated");
                if (!picker.applyingLive) Hyde.refresh();
                if (picker.useLook && !picker.applyingLive) Theme.reloadLook();
                if (nice && (picker.mode === "themes" || picker.applyingLive)) Island.close();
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
        touched = true; favsOnly = favsOnly && f.length > 0;
        said(k < 0 ? "Added to favourites" : "Removed from favourites");
        Qt.callLater(() => picker.reselect(it.name));
    }
    function toggleFavsOnly() {
        if (mode !== "themes") return;
        if (!favsOnly && !favs.length) { said("No favourites yet · Ctrl+D adds one"); return; }
        const was = onIt ? onIt.name : "";
        favsOnly = !favsOnly; touched = true; said(favsOnly ? "Showing favourites" : "Showing every theme");
        Qt.callLater(() => picker.reselect(was));
    }
    function reselect(name) {
        const j = items.findIndex(x => x.name === name);
        current = j >= 0 ? j : Math.max(0, Math.min(current, items.length - 1));
        grid.positionViewAtIndex(current, GridView.Contain);
    }
    function pickRandom() { if (items.length > 1) show((current + 1 + Math.floor(Math.random() * (items.length - 1))) % items.length); }
    function refocus(details) { if (details && details.reason === "press") Qt.callLater(picker.toGrid); }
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
        leaves: true
        count: picker.items.length
        current: picker.current
        onMoved: i => picker.show(i)
    }
    function goTab(id) { mode = id; if (!showPacks && !searchInput.activeFocus) toGrid(); }
    function chord(k, m) {
        const held = m & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier | Qt.ShiftModifier);
        const at = Nav.digitTab(k, m, modes.length);
        if (at >= 0) { goTab(modes[at]); return true; }
        if (held === Qt.ControlModifier && k === Qt.Key_D && mode === "themes") { toggleFav(current); return true; }
        if (held === Qt.ControlModifier && k === Qt.Key_R && !showPacks) { pickRandom(); return true; }
        return false;
    }
    function onGrid() {
        const it = picker.Window.activeFocusItem;
        return it === picker || it === grid || (!!it && it === grid.currentItem);
    }
    property KeyPath sidePath: KeyPath { scope: side }
    function sideKey(event) {
        const dir = Nav.chorded(event.modifiers) || event.modifiers & Qt.ShiftModifier ? "" : Nav.direction(event.key);
        const at = picker.Window.activeFocusItem;
        if (!dir || !side.visible || !sidePath.owns(at)) return false;
        if (sidePath.go(at, dir)) return true;
        if (dir === "left") { toGrid(); return true; }
        return dir === "right" || dir === "down";
    }
    readonly property var keyMap: ({ home: grid, more: themeHints.keys.map(h => ({ k: h[0] === "← → ↑ ↓" ? ["↑", "↓", "←", "→"] : h[0].split("+"), t: h[1] })).concat([{ k: ["/"], t: "Filter" }]) })
    function gridKey(event) {
        const k = event.key, m = event.modifiers;
        const step = Nav.tabCycle(k, m);
        if (step) { goTab(modes[Nav.cycleIndex(modes.indexOf(mode), modes.length, step)]); return true; }
        if (chord(k, m)) return true;
        if (showPacks || event.text === "?") return false;
        if (!guide && sideKey(event)) return true;
        const navKey = Nav.navigates(k, gridKeys.options()) || Nav.activates(k);
        if (navKey && (guide || !onGrid())) return false;
        if (((k === Qt.Key_Slash && Nav.bare(m)) || (k === Qt.Key_F && (m & Qt.ControlModifier) && !(m & (Qt.AltModifier | Qt.MetaModifier | Qt.ShiftModifier)))) && listed) { openFilter(""); return true; }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (!event.isAutoRepeat && !Nav.chorded(m)) apply(current); return true; }
        if (k === Qt.Key_Space && mode === "lock") { if (onIt && !event.isAutoRepeat && !Nav.chorded(m)) previewLockOrLogin(); return true; }
        if (k === Qt.Key_Space) { if (canPreview && !event.isAutoRepeat) previewPlaying = !previewPlaying; return true; }
        if (Nav.direction(k) === "right" && Nav.bare(m) && ((current + 1) % cols === 0 || current >= items.length - 1) && side.visible && sidePath.enter(true)) return true;
        if (navKey) return gridKeys.handle(event);
        if (listed && Nav.printable(event.text, m)) { openFilter(event.text); return true; }
        return false;
    }
    Keys.onPressed: event => {
        Island.noteKey();
        if (gridKey(event)) event.accepted = true;
    }

    Item {
        id: head
        x: Theme.s4; y: Theme.s4 + 2
        width: parent.width - Theme.s4 * 2; height: picker.mode === "wallpapers" ? Math.max(tabs.implicitHeight, guideBtn.height) : 36
        Segmented {
            id: tabs
            anchors.verticalCenter: parent.verticalCenter
            options: [{ id: "themes", label: "Themes" }, { id: "wallpapers", label: "Wallpapers" }, { id: "lock", label: "Lock" }, { id: "live", label: "Live" }, { id: "saver", label: "Screensaver" }]
            current: picker.mode
            onPicked: id => picker.mode = id
            onChangeRequested: (value, details) => picker.refocus(details)
        }
        Ui.Button {
            id: guideBtn
            visible: !picker.showPacks && (picker.guide || !picker.bare) && !searchBox.tight
            height: Theme.sp(30); size: Theme.tSub
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            text: picker.guide ? "Done" : "How to add"
            onClicked: picker.guide = !picker.guide
        }
        Ui.Button {
            visible: picker.mode === "wallpapers" && (picker.showPacks || !picker.searchOpen)
            height: Theme.sp(30); size: Theme.tSub
            anchors { right: picker.showPacks ? parent.right : guideBtn.left; rightMargin: picker.showPacks ? 0 : Theme.s2; verticalCenter: parent.verticalCenter }
            text: picker.showPacks ? "Back to wallpapers" : "Get more"
            onClicked: picker.togglePacks()
        }
        Ui.Button {
            id: favPill; height: Theme.sp(30); size: Theme.tSub
            visible: picker.mode === "themes" && !picker.showPacks && (picker.favs.length > 0 || picker.favsOnly) && x >= tabs.x + tabs.width + Theme.s2
            anchors { right: guideBtn.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
            kind: picker.favsOnly ? "primary" : "secondary"; icon: "star"; iconStyle: picker.favsOnly ? "fill" : "bold"
            text: "Favourites"; label: picker.favsOnly ? "Show every theme" : "Show favourites only"
            onClicked: picker.toggleFavsOnly()
            onChangeRequested: (value, details) => picker.refocus(details)
        }
        Label {
            visible: !picker.searchOpen && picker.mode !== "wallpapers" && x >= tabs.x + tabs.width + Theme.s2
            anchors { right: favPill.visible ? favPill.left : guideBtn.left; rightMargin: 14; verticalCenter: parent.verticalCenter }
            text: picker.mode === "saver" ? (Settings.screensaverWhen === "off" ? "Off · Settings → Screensaver"
                    : (Settings.screensaverWhen === "caffeine" ? "With Caffeine on" : "Before the lock") + " · after " + Idle.saverAfterText)
                : picker.mode === "lock" ? (picker.lockLoginSplit ? "Separate lock & login" : "Lock & login")
                : picker.mode === "live" ? "Pauses behind windows" : (picker.info.current || "").replace(/-/g, " ")
            size: Theme.tBody; weight: Theme.wMedium; color: Theme.textSecondary
        }
        Rectangle {
            id: searchBox
            readonly property real space: guideBtn.x - Theme.s2 * 2 - tabs.x - tabs.width
            readonly property bool tight: visible && space < Theme.sp(120)
            visible: picker.searchOpen && picker.listed
            anchors { right: tight ? parent.right : favPill.visible ? favPill.left : guideBtn.left; rightMargin: tight ? 0 : Theme.s2; verticalCenter: parent.verticalCenter }
            width: tight ? Math.min(Theme.sp(210), parent.width - tabs.x - tabs.width - Theme.s2) : Math.min(Theme.sp(210), space - (favPill.visible ? favPill.width + Theme.s2 : 0)); height: Theme.sp(30); radius: Theme.r2
            color: Theme.pill
            border.width: 1; border.color: searchInput.activeFocus ? Theme.accent : Theme.edge(2)
            TextInput {
                id: searchInput
                anchors { fill: parent; leftMargin: Theme.s2; rightMargin: Theme.s2 }
                verticalAlignment: TextInput.AlignVCenter
                color: Theme.textPrimary; selectionColor: Theme.accent; selectedTextColor: Theme.accentInk
                font.family: Theme.fontUi; font.pixelSize: Theme.sp(Theme.tSub)
                text: picker.searchQuery
                activeFocusOnTab: true
                Accessible.role: Accessible.EditableText
                Accessible.name: "Filter " + picker.mode
                onTextEdited: { Island.noteKey(); picker.searchQuery = text; picker.current = 0; picker.filterPicking = false; }
                Keys.onUpPressed: { Island.noteKey(); picker.filterStep(-1); }
                Keys.onDownPressed: { Island.noteKey(); picker.filterStep(1); }
                Keys.onEscapePressed: { Island.noteKey(); Island.back(); }
                Keys.onReturnPressed: event => { Island.noteKey(); if (!event.isAutoRepeat) picker.apply(picker.current); }
                Keys.onPressed: event => {
                    if (event.key !== Qt.Key_Enter && !picker.chord(event.key, event.modifiers)) { if (Readline.handleKey(searchInput, event)) searchInput.textEdited(); return; }
                    Island.noteKey(); event.accepted = true;
                    if (event.key === Qt.Key_Enter && !event.isAutoRepeat) picker.apply(picker.current);
                }
                Label {
                    visible: !searchInput.text
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Filter " + picker.mode + "…"
                    size: Theme.tSub; color: Theme.textTertiary
                }
            }
        }
        Skeleton {
            visible: picker.loading && picker.mode === "themes"
            anchors { right: guideBtn.left; rightMargin: 14; verticalCenter: parent.verticalCenter }
            width: 120; height: 12
            phase: picker.sheen
        }
    }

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
    ThemeEmpty { picker: picker; grid: grid }

    ScrollFade { flickable: grid; active: !picker.showPacks }

    ScrollHint { flickable: grid; inside: true }

    GridView {
        id: grid
        visible: !picker.showPacks
        x: Theme.s4; y: picker.galleryTop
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
        function keyPlace() { return itemAtIndex(picker.current); }
        keyNavigationEnabled: false
        Accessible.role: Accessible.List
        Accessible.name: ({ themes: "Themes", wallpapers: "Wallpapers", lock: "Lock screens", live: "Live wallpapers", saver: "Screensavers" })[picker.mode] || "Themes"
        Accessible.description: picker.items[picker.current] ? String(picker.items[picker.current].label || picker.items[picker.current].name || "") : ""

        delegate: ThemeCard {
            id: card
            gallery: grid
            FocusRing { focusOf: grid; cursor: picker.filterPicking && card.on; visible: shown && card.on; anchors.fill: card.frame; cornerRadius: card.frame.radius; z: -1 }
        }
    }

    ThemeSide {
        id: side
        picker: picker
    }
    ScrollFade { flickable: side; active: !picker.showPacks }
    ScrollHint { flickable: side; inside: true }

    Row {
        id: themeHints
        anchors { left: parent.left; leftMargin: Theme.s4; bottom: parent.bottom; bottomMargin: 14 }
        visible: !picker.showPacks && picker.items.length > 0 && Theme.textScale <= 1.5
        readonly property real room: side.x - Theme.s2 - x
        readonly property var keys: [["← → ↑ ↓", "Choose"], ...((picker.needsRender && KoiRender.state === "rendering") ? [] : [["↵", picker.needsRender ? "Render" : picker.mode === "saver" ? "Use" : "Apply"]]), ["Tab", "Options"],
                    ["Ctrl+Tab", ({ themes: "Wallpapers", wallpapers: "Lock", lock: "Live", live: "Screensaver", saver: "Themes" })[picker.mode]]]
                .concat(picker.canPreview ? [["space", picker.previewPlaying ? "Stop preview" : "Preview"]] : [])
                .concat(picker.mode === "lock" ? [["space", "Open preview"]] : [])
                .concat(picker.mode === "themes" ? [["Ctrl+D", "Favourite"]] : [])
                .concat(picker.items.length > 1 && !picker.searchOpen ? [["Ctrl+R", "Random"]] : []).concat([["Alt+1–5", "Tabs"]])
        spacing: 14
        Repeater {
            model: themeHints.keys
            Row {
                required property var modelData
                visible: x + width <= themeHints.room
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

    ThemeGuide {
        id: guideSheet
        picker: picker
        x: side.x - Theme.s1
        width: side.width + Theme.s2
    }
}
