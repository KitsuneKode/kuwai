// Mission Control: every workspace of every screen in a strip, and the
// windows of the one you're looking at laid out live (Exposé). Super+Tab or
// a four-finger pinch opens it on the screen you're on; the windows fly from
// where they are into the grid and back. Its keys: handleKey, and
// docs/manual/keybindings.md.
//
// One layer, built only while open and only on that screen (kuwai-overview:
// glass via its layer rule); the previews are live only while it shows.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.config
import qs.components
import qs.components.ui
import qs.services
import "overview.mjs" as Lay
import "../../services/keyProbe.mjs" as KeyProbe

Scope {
    id: root

    property bool open: false
    property string screenName: ""
    property var staged: null
    property var current: null
    property double openedAt: 0
    property int openMs: -1
    property bool cycled: false
    property bool lingering: false
    property bool holding: false
    property real pull: -1
    property real pullFrom: 0
    property real flung: 0
    signal next(int d)
    signal keyed(var event)
    signal typed(string text)

    // Live previews are screen captures: tell kuwai they're ours, so its
    // screen-share privacy doesn't think you're sharing.
    function hold(on) {
        if (holding === on || staged) return;
        holding = on;
        Hyprland.dispatch("kuwai.capture_hold(" + on + ", \"overview\")");
    }
    Timer {
        interval: 5000
        repeat: true
        running: root.holding
        onTriggered: Hyprland.dispatch("kuwai.capture_hold(true, \"overview\")")
    }
    Component.onCompleted: Hyprland.dispatch("kuwai.capture_reset()")
    onOpenChanged: {
        cycled = false;
        if (!open) { hold(false); lingering = true; linger.restart(); }
    }
    Timer { id: linger; interval: Theme.durGentle; onTriggered: root.lingering = false }
    Connections {
        target: Quickshell
        function onScreensChanged() { if (root.open && !Quickshell.screens.some(s => s.name === root.screenName)) root.open = false; }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "custom") { root.swiped(event.data); return; }
            if (event.name !== "openwindow" || !root.open) return;
            const addr = Island.yieldsTo(event.data);
            if (!addr) return;
            root.open = false;
            Island.giveFocus(addr);
        }
    }
    Connections { target: Island; function onDismissed() { root.open = false; } }
    Connections { target: Island; function onOverviewRequested() { if (!root.open) root.toggle(); } }

    function focusedScreen() {
        const m = Hyprland.focusedMonitor;
        if (m && Quickshell.screens.some(s => s.name === m.name)) return m.name;
        return Screens.focusedName || (Quickshell.screens[0] ? Quickshell.screens[0].name : "");
    }
    // Opens at once on the focused screen (after a key press, where you're
    // looking); the pointer's screen, asked of Hyprland, wins only when a
    // pinch opened it and the two disagree.
    function toggle() {
        if (open) { open = false; return; }
        if (Saver.locked) return;
        staged = null;
        openedAt = Date.now();
        openMs = -1;
        hold(true);
        Hyprland.refreshToplevels();
        Hyprland.refreshWorkspaces();
        Hyprland.refreshMonitors();
        screenName = focusedScreen();
        open = true;
        if (Quickshell.screens.length > 1) Screens.underPointer(looking => {
            if (root.open && looking && looking !== root.screenName && Quickshell.screens.some(s => s.name === looking) && Date.now() - root.openedAt < Theme.durSettle)
                root.screenName = looking;
        });
    }
    function swiped(data) {
        const g = Lay.swipeOf(data);
        if (!g || staged) return;
        if (g.cancelled) { settleAt(pullFrom > 0, 0); return; }
        if (g.speed !== undefined) { letGo(g.speed); return; }
        if (pull < 0) {
            if (open ? g.travel >= 0 : g.travel <= 0 || Island.authShowing) return;
            pullFrom = open ? 1 : 0;
            pull = pullFrom;
            if (!open) toggle();
        }
        pull = Lay.pullAt(pullFrom, g.travel);
        fingersGone.restart();
    }
    function letGo(speed) { settleAt(Lay.staysOpen(pull, speed), speed); }
    function settleAt(stays, speed) {
        fingersGone.stop();
        if (pull < 0) return;
        flung = speed;
        pull = -1;
        flung = 0;
        if (!stays) open = false;
    }
    Timer { id: fingersGone; interval: Theme.springGiveUpMs * 5; onTriggered: root.letGo(0) }
    // The layer lets go of the keyboard a moment after it closes; a focus
    // sent before that is undone, so it is sent again once it has.
    property string focusAddr: ""
    function focusSoon(address) {
        focusAddr = address;
        refocus.restart();
    }
    Timer {
        id: refocus
        interval: Theme.kickMs
        property int tries: 0
        onTriggered: {
            if (!root.focusAddr || root.open) { tries = 0; return; }
            Hyprland.dispatch("hl.dsp.focus({ window = " + JSON.stringify("address:" + root.focusAddr) + " })");
            if (++tries < 2) restart();
            else { tries = 0; root.focusAddr = ""; }
        }
    }
    function stage(data, screen) {
        staged = data;
        screenName = screen;
        openedAt = Date.now();
        open = true;
    }
    function key(event) { keyed(event); }
    function typeText(text) { typed(text); }

    GlobalShortcut {
        appid: "kuwai"
        name: "overview"
        description: "Mission Control: every workspace and window"
        onPressed: {
            if (root.open) { root.cycled = true; root.next(1); }
            else root.toggle();
        }
    }
    GlobalShortcut {
        appid: "kuwai"
        name: "overview-back"
        description: "Previous workspace (in Mission Control: back)"
        onPressed: {
            if (root.open) { root.cycled = true; root.next(-1); }
            else Hyprland.dispatch("kuwai.ws_back()");
        }
    }

    IpcHandler {
        target: "overview"
        function state(): string { return JSON.stringify(root.current ? root.current.report() : { open: root.open, here: false, openMs: root.openMs }); }
    }

    Variants {
        model: Quickshell.screens

        Scope {
        id: slot
        required property ShellScreen modelData
        LazyLoader {
        active: (root.open || root.lingering) && !!slot.modelData && slot.modelData.name === root.screenName
        PanelWindow {
            id: win
            readonly property ShellScreen modelData: slot.modelData
            screen: modelData

            readonly property bool here: root.open && !!modelData && modelData.name === root.screenName
            readonly property real p: show.value
            property bool drawn: false
            property bool timing: false
            property bool pointerMoved: false
            property bool dragging: false
            property bool reflowing: false
            property var cards: ({})
            property var tiles: ({})

            visible: here || show.value > 0.01
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "kuwai-overview"
            WlrLayershell.keyboardFocus: here && root.pull < 0 && !Island.authShowing ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            Spring {
                id: show
                tier: win.here ? Theme.surfaceKeyIn : Theme.surfaceKeyOut
                epsilon: 0.002
                target: win.here ? (root.pull >= 0 ? root.pull : 1) : 0
                onTargetChanged: {
                    if (root.pull >= 0 && win.here) settle();
                    else if (root.flung) velocity = root.flung;
                }
            }
            onHereChanged: if (here) start()
            Component.onCompleted: if (here) start()
            Component.onDestruction: if (root.current === win) root.current = null
            Connections { target: root; function onNext(d) { if (win.here) win.cycle(d); } }
            Connections { target: root; function onKeyed(event) { if (win.here) win.handleKey(event); } }
            Connections { target: root; function onTyped(text) { if (win.here) win.filter += text; } }
            Connections {
                target: keys ? keys.Window.window : null
                function onFrameSwapped() {
                    if (!win.here || (win.drawn && !win.timing)) return;
                    win.drawn = true;
                    win.timing = false;
                    root.openMs = Date.now() - root.openedAt;
                }
            }
            Timer { id: reflowEnd; interval: Theme.reflowMs; onTriggered: win.reflowing = false }

            function start() {
                root.current = win;
                timing = true;
                viewWs = showingWs;
                filter = "";
                zone = "windows";
                pickedAddr = root.staged ? (root.staged.focused || "") : addressOf(Hyprland.activeToplevel);
                pickedHint = 0;
                keys.forceActiveFocus();
            }

            // ── What is where ──────────────────────────────────────────────
            function addressOf(t) {
                const raw = t && String(t.address || "").replace(/^0x/, "");
                return raw && /^[0-9a-fA-F]+$/.test(raw) ? "0x" + raw : "";
            }
            function recordOf(t) {
                if (!t || !t.workspace) return null;
                const address = addressOf(t);
                if (!address) return null;
                const ipc = t.lastIpcObject || {};
                return { t, address, title: t.title || ipc.title || "", cls: ipc["class"] || "", initialTitle: ipc.initialTitle || "",
                         ws: Lay.spaceId(t.workspace.id, t.workspace.name, specialIds), wsName: t.workspace.name || "", monitor: t.monitor ? t.monitor.name : "",
                         at: ipc.at || [0, 0], size: ipc.size || [0, 0], floating: !!ipc.floating, fullscreen: ipc.fullscreen || 0,
                         pinned: !!ipc.pinned, hidden: !!ipc.hidden, mapped: ipc.mapped !== false };
            }
            function monitorOf(m) {
                const ipc = m.lastIpcObject || {};
                const turned = (ipc.transform || 0) % 2 === 1;
                const s = m.scale || ipc.scale || 1;
                const sp = ipc.specialWorkspace && ipc.specialWorkspace.name ? String(ipc.specialWorkspace.name) : "";
                return { name: m.name, x: m.x, y: m.y, w: (turned ? m.height : m.width) / s, h: (turned ? m.width : m.height) / s,
                         active: m.activeWorkspace ? m.activeWorkspace.id : 0, special: sp, make: ipc.make || "" };
            }
            readonly property var specialIds: Lay.specialIds(Hyprland.workspaces.values.map(w => w.name))
            readonly property var mons: root.staged ? root.staged.monitors : Hyprland.monitors.values.map(m => monitorOf(m))
            function monitorNamed(name) { return mons.find(m => m.name === name) || null; }
            readonly property var mon: monitorNamed(modelData.name) || ({ name: modelData.name, x: 0, y: 0, w: width, h: height, active: 1, special: "", make: "" })
            readonly property int base: Island.wsBases[mon.name] !== undefined ? Island.wsBases[mon.name] : Math.floor((Math.max(1, mon.active) - 1) / 10) * 10
            readonly property var wins: {
                if (root.staged) return root.staged.windows.map(w => Object.assign({ t: null, mapped: true, hidden: false, floating: false, fullscreen: 0, pinned: false, initialTitle: "", wsName: "" }, w));
                const out = [];
                for (const t of Hyprland.toplevels.values) {
                    const r = recordOf(t);
                    if (r && r.mapped) out.push(r);
                }
                return out;
            }
            readonly property var byAddr: {
                const o = {};
                for (const r of wins) o[r.address] = r;
                return o;
            }
            function windowsOf(wsId) { return Lay.spatialOrder(wins.filter(r => r.ws === wsId)); }
            readonly property var spaces: {
                const src = root.staged ? root.staged.workspaces : Hyprland.workspaces.values.map(w => ({ id: Lay.spaceId(w.id, w.name, specialIds), name: w.name, monitor: w.monitor ? w.monitor.name : "" }));
                const counts = {};
                for (const r of wins) counts[r.ws] = (counts[r.ws] || 0) + 1;
                const left = name => { const m = monitorNamed(name); return m ? m.x : 0; };
                const valid = src.filter(w => w && w.monitor && w.id !== 0);
                const mine = valid.filter(w => w.id > 0 && w.monitor === mon.name).sort((a, b) => a.id - b.id);
                const others = valid.filter(w => w.id > 0 && w.monitor !== mon.name).sort((a, b) => left(a.monitor) - left(b.monitor) || a.id - b.id);
                const specials = valid.filter(w => w.id < 0 && counts[w.id]).sort((a, b) => String(a.name).localeCompare(String(b.name)));
                const tag = (list, group) => list.map(w => ({ id: w.id, name: String(w.name), monitor: w.monitor, group, count: counts[w.id] || 0 }));
                return tag(mine, "mine").concat(tag(others, "other"), tag(specials, "special"));
            }
            readonly property var spaceIds: spaces.map(s => s.id)
            readonly property var mineIds: spaces.filter(s => s.group === "mine").map(s => s.id)
            readonly property var restIds: spaces.filter(s => s.group !== "mine").map(s => s.id)
            readonly property int showingWs: {
                const sp = mon.special ? spaces.find(s => s.name === mon.special) : null;
                return sp ? sp.id : mon.active;
            }
            function spaceById(id) { return spaces.find(s => s.id === id) || null; }
            function leadsGroup(s) {
                const i = spaceIds.indexOf(s.id);
                return i > 0 && spaces[i - 1].group !== s.group;
            }
            function screenLabel(name) {
                if (/^eDP/.test(name)) return "Laptop";
                const m = monitorNamed(name);
                return ((m && m.make) || name).split(" ")[0];
            }
            function tileText(s) {
                if (s.id < 0) return Lay.specialInfo(s.name).label;
                return (s.group === "other" ? screenLabel(s.monitor) + " · " : "") + Lay.spaceNumber(s.id);
            }
            function spaceName(s) {
                if (s.id < 0) return Lay.specialInfo(s.name).label;
                return "Workspace " + Lay.spaceNumber(s.id) + (s.group === "other" ? ", " + screenLabel(s.monitor) : "");
            }
            function spaceText(r) {
                if (r.ws < 0) return Lay.specialInfo(r.wsName).label;
                const s = spaceById(r.ws);
                return s ? tileText(s) : String(Lay.spaceNumber(r.ws));
            }
            function thumbsOf(s) {
                const m = monitorNamed(s.monitor) || mon;
                return wins.filter(r => r.ws === s.id && Lay.visibleOn(r, m)).map(r => r.address);
            }
            function appEntry(r) { return r && r.cls ? DesktopEntries.heuristicLookup(r.cls) : null; }
            function appName(r) { const e = appEntry(r); return e && e.name ? e.name : (r ? Lay.className(r.cls) : ""); }
            function iconFor(r) { const e = appEntry(r); return e && e.icon ? NotifAdapters.iconSource(e.icon) : ""; }

            // ── What is shown, and the pick ────────────────────────────────
            property int viewWs: 0
            property string filter: ""
            property string zone: "windows"
            readonly property var shown: {
                if (filter.trim() === "") return windowsOf(viewWs);
                const found = wins.filter(r => Lay.matches(Object.assign({ app: appName(r) }, r), filter));
                const rank = id => { const i = spaceIds.indexOf(id); return i < 0 ? 1e6 : i; };
                return Lay.spatialOrder(found).sort((a, b) => rank(a.ws) - rank(b.ws));
            }
            readonly property var shownAddrs: shown.map(r => r.address)
            readonly property var matchCount: {
                const o = {};
                if (filter.trim() !== "") for (const r of shown) o[r.ws] = (o[r.ws] || 0) + 1;
                return o;
            }
            readonly property string focusZone: shown.length ? zone : "spaces"
            property string pickedAddr: ""
            property int pickedHint: 0
            readonly property int picked: {
                const n = shown.length;
                if (!n) return -1;
                const i = shownAddrs.indexOf(pickedAddr);
                return i >= 0 ? i : Math.max(0, Math.min(n - 1, pickedHint));
            }
            readonly property string chosenAddr: focusZone === "windows" && picked >= 0 ? shownAddrs[picked] || "" : ""
            readonly property var pickedRec: picked >= 0 ? shown[picked] : null
            onFilterChanged: { pickedAddr = ""; pickedHint = 0; }
            function select(i) {
                if (i < 0 || i >= shown.length) return;
                pickedAddr = shown[i].address;
                pickedHint = i;
                zone = "windows";
            }
            function selectAddress(a) { select(shownAddrs.indexOf(a)); }

            // ── Layout ─────────────────────────────────────────────────────
            readonly property real edgeX: Theme.s5 * 3
            readonly property real stripTop: Theme.s5 * 2
            readonly property real leadW: Theme.s5
            readonly property real tileLabelH: Theme.sp(Theme.tFootnote) + Theme.s3
            readonly property real titleH: Theme.sp(Theme.tSub) + Theme.s3 + Theme.s2
            readonly property real hintsH: Theme.sp(Theme.tFootnote) + Theme.s3
            readonly property real tileW: {
                const leads = spaces.filter(s => leadsGroup(s)).length * leadW;
                const room = width - 2 * edgeX - leads - Theme.s4 * (spaces.length + 1);
                return Math.max(Theme.s5 * 2, Math.min(Theme.panelS / 2, room / Math.max(4, spaces.length + 0.55)));
            }
            readonly property real tileH: tileW * mon.h / Math.max(1, mon.w)
            readonly property var lay: Lay.packRows(shown, grid ? grid.width : 0, grid ? grid.height : 0,
                { gapX: Theme.s5 * 2, gapY: Theme.s5, labelH: titleH, maxScale: 1, fallback: { w: mon.w, h: mon.h } })
            readonly property var rectOf: {
                const o = {};
                shown.forEach((r, i) => {
                    const b = lay.rects[i];
                    if (b && grid) o[r.address] = { x: b.x + grid.x, y: b.y + grid.y, w: b.w, h: b.h };
                });
                return o;
            }
            // Where a window really is on this screen, for the flight in and
            // out: only one you can see now (on what this screen shows).
            function flightOf(r) {
                if (Theme.reduceMotion || root.staged || r.ws !== showingWs || !Lay.visibleOn(r, mon)) return null;
                return { x: r.at[0] - mon.x, y: r.at[1] - mon.y, w: r.size[0], h: r.size[1] };
            }

            // ── Doing ──────────────────────────────────────────────────────
            function dispatch(what) { if (!root.staged) Hyprland.dispatch(what); }
            function toggleSpecial(name) {
                const short = Lay.shortSpecial(name);
                if (/^[A-Za-z0-9._-]+$/.test(short)) dispatch("hl.dsp.workspace.toggle_special(" + JSON.stringify(short) + ")");
            }
            function focusWindow(r) {
                if (!r) return;
                root.open = false;
                const target = JSON.stringify("address:" + r.address);
                if (r.wsName === "special:minimized") {
                    dispatch("hl.dsp.window.move({ window = " + target + ", workspace = " + (mon.active > 0 ? mon.active : 1) + " })");
                } else if (r.ws > 0) {
                    const m = monitorNamed(r.monitor);
                    if (m && m.special) toggleSpecial(m.special);
                }
                dispatch("hl.dsp.focus({ window = " + target + " })");
                if (!root.staged) root.focusSoon(r.address);
            }
            function goSpace(s) {
                if (!s) return;
                root.open = false;
                if (s.id < 0) {
                    if (!mons.some(m => m.special === s.name)) toggleSpecial(s.name);
                    return;
                }
                const screen = s.monitor || mon.name;
                if (Island.desktops && screen === mon.name) dispatch("kuwai.desktop(" + Lay.spaceNumber(s.id) + ", " + JSON.stringify(screen) + ")");
                else dispatch("kuwai.show_ws(" + JSON.stringify(screen) + ", " + s.id + ")");
            }
            function moveWindow(r, s) {
                if (!r || !s || r.ws === s.id) return;
                const to = s.id > 0 ? String(s.id) : JSON.stringify(s.name);
                dispatch("hl.dsp.window.move({ window = " + JSON.stringify("address:" + r.address) + ", workspace = " + to + ", follow = false })");
                Qt.callLater(Hyprland.refreshToplevels);
            }
            function moveTo(s) {
                const r = pickedRec;
                if (!r || focusZone !== "windows" || !s) return;
                moveWindow(r, s);
                if (filter === "") viewWs = s.id;
                pickedAddr = r.address;
            }
            function moveAlong(d) {
                const r = pickedRec;
                if (!r) return;
                const fresh = Lay.nextFree(spaceIds, base);
                const alone = (spaceById(r.ws) || { count: 0 }).count <= 1;
                const ids = mineIds.concat(spaceIds.indexOf(fresh) < 0 && !alone ? [fresh] : [], restIds.filter(id => id > 0));
                const i = ids.indexOf(r.ws);
                if (i < 0 || i + d < 0 || i + d >= ids.length) return;
                moveTo(spaceById(ids[i + d]) || { id: ids[i + d], monitor: mon.name });
            }
            function reflow() {
                reflowing = !Theme.reduceMotion;
                reflowEnd.restart();
            }
            function closeWindow(r) {
                if (!r) return;
                if (r.address === chosenAddr) pickedHint = picked;
                reflow();
                dispatch("hl.dsp.window.close({ window = " + JSON.stringify("address:" + r.address) + " })");
                Qt.callLater(Hyprland.refreshToplevels);
            }
            function browse(id) {
                viewWs = id;
                pickedAddr = "";
                pickedHint = 0;
                zone = "windows";
            }
            function stepSpace(d) {
                const i = spaceIds.indexOf(viewWs);
                if (i < 0) { if (spaceIds.length) browse(spaceIds[0]); return; }
                browse(spaceIds[Math.max(0, Math.min(spaceIds.length - 1, i + d))]);
                zone = "spaces";
            }
            function jump(n) {
                const id = base + n;
                const s = spaceById(id);
                if (!s) goSpace({ id, monitor: mon.name, group: "mine" });
                else if (viewWs === id) goSpace(s);
                else browse(id);
            }
            function cycle(d) {
                zone = "windows";
                if (filter !== "") { if (shown.length) select((Math.max(0, picked) + d + shown.length) % shown.length); return; }
                const t = Lay.cycleTarget(spaces, id => windowsOf(id).length, viewWs, picked, shown.length, d);
                if (!t) return;
                if (t.ws !== viewWs) viewWs = t.ws;
                select(t.index);
            }
            function step(dir) {
                if (focusZone === "spaces") {
                    if (dir === "left" || dir === "right") stepSpace(dir === "right" ? 1 : -1);
                    else if (dir === "down" && shown.length) zone = "windows";
                    return;
                }
                const i = Lay.neighbour(lay.rects, picked, dir);
                if (i >= 0) select(i);
                else if (dir === "up") zone = "spaces";
            }
            function activate() {
                if (focusZone === "spaces") goSpace(spaceById(viewWs) || { id: viewWs, monitor: mon.name, group: "mine" });
                else focusWindow(pickedRec);
            }
            function handleKey(event) {
                const k = event.key, mods = event.modifiers;
                const ctrl = !!(mods & Qt.ControlModifier), shift = !!(mods & Qt.ShiftModifier);
                const alt = !!(mods & Qt.AltModifier), meta = !!(mods & Qt.MetaModifier);
                const typing = filter !== "";
                const digit = Lay.digitOf(event.nativeScanCode || 0, k);
                const arrows = { [Qt.Key_Left]: "left", [Qt.Key_Right]: "right", [Qt.Key_Up]: "up", [Qt.Key_Down]: "down" };
                const vim = { [Qt.Key_H]: "left", [Qt.Key_J]: "down", [Qt.Key_K]: "up", [Qt.Key_L]: "right" };
                const dir = !shift && !ctrl ? (arrows[k] || (alt && vim[k]) || "") : "";
                const text = event.text || "";
                if (k === Qt.Key_Escape) { if (typing) filter = ""; else root.open = false; }
                else if (k === Qt.Key_Tab || k === Qt.Key_Backtab) { if (meta) root.cycled = true; cycle(k === Qt.Key_Backtab || shift ? -1 : 1); }
                else if (k === Qt.Key_Return || k === Qt.Key_Enter) activate();
                else if (k === Qt.Key_Delete || (ctrl && k === Qt.Key_W)) { if (!event.isAutoRepeat && focusZone === "windows") closeWindow(pickedRec); }
                else if (k === Qt.Key_Backspace) { if (typing) filter = ctrl ? "" : filter.slice(0, -1); }
                else if (ctrl && k === Qt.Key_U) filter = "";
                else if (digit && shift && !alt && (!typing || ctrl)) moveTo(spaceById(base + digit) || { id: base + digit, monitor: mon.name });
                else if (digit && !typing && !ctrl && !alt && !shift) jump(digit);
                else if (shift && !ctrl && !alt && (k === Qt.Key_Left || k === Qt.Key_Right)) moveAlong(k === Qt.Key_Right ? 1 : -1);
                else if (k === Qt.Key_PageDown || (ctrl && k === Qt.Key_Right)) stepSpace(1);
                else if (k === Qt.Key_PageUp || (ctrl && k === Qt.Key_Left)) stepSpace(-1);
                else if (k === Qt.Key_Home && shown.length) select(0);
                else if (k === Qt.Key_End && shown.length) select(shown.length - 1);
                else if (dir) step(dir);
                else if (text.length === 1 && text.charCodeAt(0) >= 32 && !ctrl && !alt && !meta && (typing || text !== " ")) { filter += text; zone = "windows"; }
                else return false;
                return true;
            }

            function boxOf(item) {
                if (!item || !item.visible) return null;
                const at = item.mapToItem(null, 0, 0);
                return [Math.round(at.x), Math.round(at.y), Math.round(item.width), Math.round(item.height)];
            }
            function report() {
                return { open: root.open, here: win.here, screen: root.screenName, openMs: root.openMs, settled: show.settled, value: show.value,
                         zone: focusZone, view: viewWs, picked: chosenAddr, index: picked, filter: filter.length, cycled: root.cycled, pointerMoved,
                         shown: shown.map(r => ({ address: r.address, ws: r.ws, box: boxOf(cards[r.address]) })),
                         spaces: spaces.map(s => ({ id: s.id, name: s.name, group: s.group, count: s.count, box: boxOf(tiles[s.id]) })),
                         plus: boxOf(plusTile), keys: KeyProbe.describe(keys.Window.active, keys.Window.window ? keys.Window.window.activeFocusItem : null, true) };
            }

            // ── The picture ────────────────────────────────────────────────
            Rectangle {
                anchors.fill: parent
                color: Qt.alpha(Theme.glassTintElevated, Theme.glassTintElevated.a * Math.max(0, Math.min(1, show.value)))
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.open = false
                    Accessible.role: Accessible.Button
                    Accessible.name: "Close Mission Control"
                    Accessible.onPressAction: root.open = false
                }
            }
            HoverHandler {
                id: pointer
                property point first
                property bool seen: false
                onPointChanged: {
                    const at = point.position;
                    if (!seen) { first = at; seen = true; return; }
                    if (!win.pointerMoved && Math.abs(at.x - first.x) + Math.abs(at.y - first.y) > Theme.s2) win.pointerMoved = true;
                }
            }

            Item {
                id: keys
                anchors.fill: parent
                focus: win.here
                Keys.onPressed: event => { if (win.handleKey(event)) event.accepted = true; }
                // Cycling with Super held (Super+Tab, Tab, Tab): let go to go.
                Keys.onReleased: event => {
                    const k = event.key;
                    if (root.cycled && (k === Qt.Key_Super_L || k === Qt.Key_Super_R || k === Qt.Key_Meta)) {
                        root.cycled = false;
                        win.activate();
                        event.accepted = true;
                    }
                }
                Accessible.role: Accessible.Pane
                Accessible.name: "Mission Control"
                Accessible.description: win.focusZone === "spaces" ? win.spaceName(win.spaceById(win.viewWs) || { id: win.viewWs, group: "mine" })
                                      : win.pickedRec ? (win.pickedRec.title || win.appName(win.pickedRec)) + ", " + win.spaceText(win.pickedRec) : ""

                Item {
                    anchors.fill: parent
                    opacity: Math.max(0, Math.min(1, show.value))

                    Row {
                        id: strip
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: win.stripTop - (Theme.reduceMotion ? 0 : Theme.s2 * (1 - show.value))
                        spacing: Theme.s4
                        Repeater {
                            model: SettledModel { source: win.drawn ? win.mineIds : []; comparisonMode: ObjectComparison.Identity }
                            delegate: OverviewSpace { view: win }
                        }
                        Item {
                            id: plusTile
                            width: win.tileW * 0.55
                            height: win.tileH + win.tileLabelH
                            GlassCard {
                                id: plus
                                width: parent.width
                                height: win.tileH
                                radius: Theme.r1
                                Icon { anchors.centerIn: parent; name: "plus"; size: Theme.sp(Theme.glyphL); color: Theme.textSecondary }
                                Rectangle {
                                    anchors.fill: parent
                                    radius: plus.radius
                                    color: "transparent"
                                    border.width: plusDrop.containsDrag ? 2 : 1
                                    border.color: plusDrop.containsDrag ? Theme.accent : plusHover.hovered ? Theme.edge(4) : Theme.edge(1)
                                }
                            }
                            HoverHandler { id: plusHover; cursorShape: Qt.PointingHandCursor }
                            MouseArea { anchors.fill: plus; onClicked: win.goSpace({ id: Lay.nextFree(win.spaceIds, win.base), monitor: win.mon.name, group: "mine" }) }
                            DropArea {
                                id: plusDrop
                                anchors.fill: plus
                                keys: ["kuwai-window"]
                                onDropped: d => { if (d.source && d.source.rec) win.moveWindow(d.source.rec, { id: Lay.nextFree(win.spaceIds, win.base) }); }
                            }
                            Accessible.role: Accessible.Button
                            Accessible.name: "New workspace"
                            Accessible.onPressAction: win.goSpace({ id: Lay.nextFree(win.spaceIds, win.base), monitor: win.mon.name, group: "mine" })
                        }
                        Repeater {
                            model: SettledModel { source: win.drawn ? win.restIds : []; comparisonMode: ObjectComparison.Identity }
                            delegate: OverviewSpace { view: win }
                        }
                    }

                    Chip {
                        visible: win.filter !== ""
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: grid.y - height - Theme.s3
                        icon: "magnifying-glass"
                        text: win.filter
                        tone: Theme.textPrimary
                        maxWidth: win.width / 2
                    }
                    Label {
                        visible: win.shown.length === 0
                        width: Math.min(implicitWidth, grid.width)
                        x: grid.x + (grid.width - width) / 2
                        y: grid.y + (grid.height - height) / 2
                        elide: Text.ElideRight
                        text: win.filter !== "" ? "No windows match “" + win.filter + "”" : "No windows on this space"
                        size: Theme.tCallout
                        color: Theme.textTertiary
                    }
                    KeyHints {
                        id: hints
                        width: parent.width - 2 * win.edgeX
                        x: win.edgeX + Math.max(0, (width - childrenRect.width) / 2)
                        y: parent.height - win.hintsH - Theme.s5
                        hints: !win.drawn ? [] : win.focusZone === "spaces"
                            ? [["←→", "Spaces"], ["↓", "Windows"], ["↵", "Go there"], ["esc", "Back"]]
                            : [["←→↑↓", "Choose"], ["Tab", "Next"], ["↵", "Go"], ["1–9", "Space"], ["⇧←→", "Move"], ["Del", "Close"], ["esc", "Back"]]
                    }
                }

                Item {
                    id: grid
                    x: win.edgeX
                    y: win.stripTop + win.tileH + win.tileLabelH + Theme.s5 * 2 + Theme.sp(Theme.tBody)
                    width: win.width - 2 * win.edgeX
                    height: Math.max(0, win.height - y - win.hintsH - Theme.s5 * 2)
                }
                Repeater {
                    model: SettledModel { source: win.drawn ? win.shownAddrs : []; comparisonMode: ObjectComparison.Identity }
                    delegate: OverviewCard { view: win }
                }
            }
        }
        }
        }
    }
}
