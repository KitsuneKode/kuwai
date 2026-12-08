pragma Singleton

// The window switcher's state (the panel is modules/island/SwitcherPanel).
//
//   Alt+Tab        hold Alt, tap Tab to step; let go of Alt to switch
//   Alt+`          only this workspace's windows (Shift steps back; Tab widens)
//   Super+Alt+`    only the focused app's windows (Super+Ctrl+Tab: as Alt+`)
//   a quick flick  (Alt released within 140 ms) switches without any UI
//   in the panel   ←→ step · ↵ switch · Esc cancel · Q close the selected
//                  window · ` or W only this workspace · M minimized · hover picks, click switches
//
// kuwai (hypr/kuwai/binds.lua) sends kuwai:switch-next / -ws / -app (and -prev) on the
// keys and kuwai:switch-commit when Alt (or Ctrl/Super for Super+Ctrl+Tab) comes up; the global shortcuts live in
// modules/Shortcuts.qml. Most-recently-used order is kept here from Hyprland's
// focus events as they happen, so opening needs no IPC round trip.
//
// Ported from snappy-switcher's good parts: MRU order, hold-and-release, the
// silent quick switch, follow the focused monitor, a current-workspace
// filter, icons with a letter fallback — plus live previews and app cycling.

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import "switcher.mjs" as Logic

Singleton {
    id: root

    property bool active: false        // between the first Tab and commit/cancel
    property bool shown: false         // the panel is up (after the flick window)
    property bool appOnly: false
    property bool workspaceOnly: false
    property bool minimizedOnly: false
    property string appClass: ""
    property int index: 0
    readonly property string scope: Logic.scopeOf(appOnly, workspaceOnly)
    property var staged: null

    // ── MRU, from focus events ───────────────────────────────────────────
    property var mru: []               // addresses, most recent first
    // From Hyprland's own focus event (activewindowv2>>ADDRESS): authoritative
    // and immediate, unlike the derived activeToplevel.
    function touch(a) {
        if (!a) return;
        a = String(a).replace(/^0x/, "");
        if (root.mru[0] === a) return;
        root.mru = [a, ...root.mru.filter(x => x !== a)].slice(0, 200);
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "activewindowv2") root.touch(event.data);
        }
    }

    // Seed once from Hyprland's own focus history (the shell may start after
    // you've been working); from then on focus events keep it current.
    Timer {
        interval: 1500; running: true
        onTriggered: {
            const seen = Hyprland.toplevels.values.filter(t => t.lastIpcObject && t.lastIpcObject.focusHistoryID !== undefined);
            seen.sort((a, b) => a.lastIpcObject.focusHistoryID - b.lastIpcObject.focusHistoryID);
            const seeded = seen.map(t => t.address);
            root.mru = [...root.mru, ...seeded.filter(a => root.mru.indexOf(a) < 0)];
        }
    }
    Component.onCompleted: Hyprland.refreshToplevels()

    function classOf(t) { return t && t.lastIpcObject ? (t.lastIpcObject["class"] || "") : ""; }
    function usable(t) {
        if (!t || !t.wayland || !t.workspace) return false;
        const ws = t.workspace;
        return minimizedOnly ? ws.name === "special:minimized" : !(ws.name === "special:minimized");
    }

    readonly property var list: {
        const all = staged ? staged.windows : Hyprland.toplevels.values.filter(usable);
        const ws = staged ? staged.workspace : (Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : null);
        return Logic.within(Logic.byRecent(all, mru, t => t.address), {
            scope, appClass, workspaceId: ws,
            classOf: t => root.classOf(t), workspaceOf: t => t.workspace ? t.workspace.id : null
        });
    }
    property var minimized: Hyprland.toplevels.values.filter(t => t.workspace && t.workspace.name === "special:minimized")
    readonly property int minimizedCount: minimized.length
    readonly property string minimizedKey: minimized.map(t => Logic.bareAddress(t.address)).join(",")
    property var minMeta: []
    property bool minReadAgain: false
    onMinimizedKeyChanged: {
        if (minimizedCount > 0) readMinimized();
        else minMeta = [];
    }
    function readMinimized() {
        if (minRead.running) minReadAgain = true;
        else minRead.running = true;
    }
    Process {
        id: minRead
        command: ["hyprctl", "lua", "return kuwai.minimized_json()"]
        stdout: StdioCollector {
            onStreamFinished: {
                const meta = Logic.parseMinimized(text);
                if (meta) root.minMeta = meta;
            }
        }
        onExited: if (root.minReadAgain) { root.minReadAgain = false; running = true; }
    }
    function originFor(t) { return Logic.originOf(minMeta, t ? t.address : ""); }
    function currentWorkspace() {
        const id = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 0;
        return Logic.validWorkspace(id) ? id : 1;
    }

    readonly property var selected: list.length ? list[Math.max(0, Math.min(index, list.length - 1))] : null

    property string pinnedAddr: ""
    onListChanged: {
        if (!active) return;
        if (pinnedAddr) {
            const i = list.findIndex(t => t.address === pinnedAddr);
            if (i >= 0) { index = i; return; }
        }
        if (list.length) {
            index = Math.max(0, Math.min(index, list.length - 1));
            pinnedAddr = list[index].address;
        } else {
            index = 0;
            pinnedAddr = "";
        }
    }
    onIndexChanged: if (active && list.length) pinnedAddr = list[Math.max(0, Math.min(index, list.length - 1))].address

    // ── Flow ─────────────────────────────────────────────────────────────
    function press(key) {
        const m = Logic.move(active, scope, key);
        if (!m) return;
        if (minimizedOnly) { if (active) step(m.dir); return; }
        if (m.kind === "step") { step(m.dir); return; }
        if (m.kind === "rescope") { rescope(m.scope, m.dir); return; }
        if (Hyprland.activeToplevel) touch(Hyprland.activeToplevel.address);
        Hyprland.refreshToplevels();
        minimizedOnly = false;
        setScope(m.scope);
        active = true;
        index = Logic.openAt(list.length, m.dir, list.findIndex(t => t.address === mru[0]));
        pinnedAddr = selected ? selected.address : "";
        reveal.restart();
    }
    function setScope(s) {
        appClass = s === "app" ? (classOf(Hyprland.activeToplevel) || (list.length ? classOf(list[0]) : "")) : "";
        appOnly = s === "app";
        workspaceOnly = s === "workspace";
    }
    function rescope(s, dir) {
        const kept = selected ? selected.address : pinnedAddr;
        setScope(s);
        index = Logic.rescopedAt(list.map(t => t.address), kept, dir, mru[0] || "");
        pinnedAddr = selected ? selected.address : "";
        if (!shown && Logic.worthShowing(list.length) && !reveal.running) reveal.restart();
    }
    function beginMinimized() {
        Hyprland.refreshToplevels();
        if (active && minimizedOnly) { step(1); return; }
        reveal.stop();
        minimizedOnly = true;
        appOnly = false;
        workspaceOnly = false;
        appClass = "";
        active = true;
        index = 0;
        pinnedAddr = selected ? selected.address : "";
        readMinimized();
        shown = true;
        Hyprland.dispatch("kuwai.capture_hold(true, \"switcher\")");
        Island.open("switcher", "", "key");
    }
    function toggleMinimized() {
        if (!active || (!minimizedOnly && minimizedCount === 0)) return;
        reveal.stop();
        Hyprland.refreshToplevels();
        if (minimizedOnly) {
            minimizedOnly = false;
            setScope("all");
            index = Logic.openAt(list.length, 1, list.findIndex(t => t.address === mru[0]));
        } else {
            minimizedOnly = true;
            setScope("all");
            readMinimized();
            index = 0;
        }
        pinnedAddr = selected ? selected.address : "";
    }
    function restoreAddress(address, workspace) {
        const addr = Logic.bareAddress(address);
        if (!addr) return;
        Island.closeSpecial();
        const ws = Logic.validWorkspace(workspace) ? Number(workspace) : currentWorkspace();
        Hyprland.dispatch("hl.dsp.window.move({ window = " + JSON.stringify("address:0x" + addr) + ", workspace = " + ws + " })");
        Hyprland.dispatch("hl.dsp.focus({ window = " + JSON.stringify("address:0x" + addr) + " })");
    }
    function restoreToOrigin() {
        if (!active || !minimizedOnly) return;
        const t = selected;
        finish();
        if (t) restoreAddress(t.address, originFor(t));
    }
    function restoreMany(items, workspace) {
        const plan = Logic.restorePlan((items || []).map(t => t ? t.address : ""), minMeta, Logic.validWorkspace(workspace) ? Number(workspace) : currentWorkspace());
        if (!plan.moves.length) return;
        Island.closeSpecial();
        for (const m of plan.moves)
            Hyprland.dispatch("hl.dsp.window.move({ window = " + JSON.stringify("address:0x" + m.address) + ", workspace = " + m.ws + ", follow = false })");
        if (plan.focus) Hyprland.dispatch("hl.dsp.focus({ window = " + JSON.stringify("address:0x" + plan.focus) + " })");
    }
    function restoreAllMinimized() {
        const items = list.slice();
        finish();
        restoreMany(items, currentWorkspace());
    }
    function step(d) {
        if (!list.length) return;
        index = (index + d + list.length) % list.length;
    }
    function commit() {
        if (!active) return;
        const t = selected;
        const hadPanel = shown;
        const wasMin = minimizedOnly;
        finish();
        if (!t) return;
        if (wasMin) { restoreAddress(t.address); return; }
        // With the panel up, the island holds the keyboard; focusing now would
        // be undone the moment it lets go. Focus just after it has.
        if (hadPanel) { pendingFocus = t.address; focusLater.restart(); }
        else focus(t.address);
    }
    property string pendingFocus: ""
    function focus(address) {
        const addr = String(address || "").replace(/^0x/i, "");
        if (/^[0-9a-fA-F]+$/.test(addr)) Hyprland.dispatch(`hl.dsp.focus({window = 'address:0x${addr}'})`);
    }
    // Twice: the island's keyboard release isn't on a fixed clock, and focusing
    // the already-focused window again is harmless.
    Timer { id: focusLater; interval: 60; onTriggered: { if (root.pendingFocus) root.focus(root.pendingFocus); focusAgain.restart(); } }
    Timer { id: focusAgain; interval: 160; onTriggered: { if (root.pendingFocus) root.focus(root.pendingFocus); root.pendingFocus = ""; } }
    function cancel() { if (active) finish(); }
    function closeSelected() {
        const t = selected;
        const addr = t ? String(t.address || "").replace(/^0x/i, "") : "";
        if (addr && /^[0-9a-fA-F]+$/.test(addr)) Hyprland.dispatch(`hl.dsp.window.close({window = 'address:0x${addr}'})`);
    }
    function toggleWorkspaceOnly() { if (active && !minimizedOnly) rescope(workspaceOnly ? "all" : "workspace", 1); }
    function finish() {
        reveal.stop();
        active = false;
        minimizedOnly = false;
        if (shown) {
            shown = false;
            if (Island.panel === "switcher") Island.close();
            Hyprland.dispatch("kuwai.capture_hold(false, \"switcher\")");
        }
    }
    // The quick flick: no UI unless Alt is still held after 140 ms.
    Timer {
        id: reveal
        interval: 140
        onTriggered: {
            if (!root.active || !Logic.worthShowing(root.list.length)) return;
            root.shown = true;
            Hyprland.dispatch("kuwai.capture_hold(true, \"switcher\")");   // live previews aren't a screen share
            Island.open("switcher", "", "key");
        }
    }
    Timer {
        interval: 5000
        repeat: true
        running: root.shown
        onTriggered: Hyprland.dispatch("kuwai.capture_hold(true, \"switcher\")")
    }
    // If the island closes the panel (click outside, Esc), the switch is off.
    Connections {
        target: Island
        function onPanelChanged() {
            if (Island.panel === "switcher" && !root.shown) { Island.close(); return; }
            if (root.shown && Island.panel !== "switcher") root.finish();
        }
    }
}
