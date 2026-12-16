import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services

Scope {
    id: workspaces
    required property var win
    readonly property int activeWs: win.monitor && win.monitor.activeWorkspace ? win.monitor.activeWorkspace.id : 1
    property string special: ""
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "activespecial") return;
            const [ws, mon] = event.data.split(",");
            if (mon === win.screenName) workspaces.special = ws || "";
        }
    }
    readonly property var mine: Hyprland.workspaces.values.filter(w => w.id > 0 && w.monitor === win.monitor)
    readonly property int wsBlock: {
        const known = Island.wsBases[win.screenName];
        if (known !== undefined) return Math.floor(known / 10);
        if (win.screenName.startsWith("eDP")) return 0;
        const counts = {};
        for (const w of mine) { const b = Math.floor((w.id - 1) / 10); if (b > 0) counts[b] = (counts[b] || 0) + 1; }
        let best = 1, n = -1;
        for (const b in counts) if (counts[b] > n) { n = counts[b]; best = Number(b); }
        return best;
    }
    readonly property int wsBase: wsBlock * 10
    readonly property bool focusedHere: win.screenName === Screens.focusedName
    readonly property var screenWin: {
        const a = Hyprland.activeToplevel;
        if (focusedHere && a && a.workspace && a.workspace.id === activeWs) return a;
        const here = Hyprland.toplevels.values.filter(t => t.workspace && t.workspace.id === activeWs && t.workspace.name !== "special:minimized");
        if (!here.length) return null;
        const rank = t => { const i = Switcher.mru.indexOf(t.address); return i < 0 ? 1e6 : i; };
        return here.slice().sort((x, y) => rank(x) - rank(y))[0];
    }
    readonly property var deskCount: {
        const count = {};
        if (!Island.desktops) return count;
        for (const w of Hyprland.workspaces.values) if (w.id > 0) { const n = (w.id - 1) % 10 + 1; count[n] = (count[n] || 0) + (w.toplevels ? w.toplevels.values.length : 0); }
        return count;
    }
    readonly property int wsNeed: {
        const inBlock = id => id > wsBase && id <= wsBase + 10;
        let n = Settings.workspaceCount;
        if (inBlock(activeWs)) n = Math.max(n, activeWs - wsBase);
        if (Island.desktops) { for (const k in deskCount) if (deskCount[k] > 0) n = Math.max(n, Number(k)); }
        else for (const w of mine) if (inBlock(w.id) && w.toplevels && w.toplevels.values.length > 0) n = Math.max(n, w.id - wsBase);
        return Math.min(10, n);
    }
    property int wsHeld: 0
    onWsNeedChanged: { if (wsNeed > wsHeld) wsHeld = wsNeed; wsShrink.restart(); }
    Timer { id: wsShrink; interval: 2500; onTriggered: { if (win.hovered) restart(); else workspaces.wsHeld = workspaces.wsNeed; } }
    readonly property int wsShown: Math.max(wsNeed, wsHeld)
    readonly property var deskList: {
        if (!Island.desktops) return null;
        const out = [];
        for (let i = 1; i <= wsShown; i++) out.push({ id: wsBase + i, desktop: i, guest: false, windows: deskCount[i] || 0, used: (deskCount[i] || 0) > 0 });
        return out;
    }
    readonly property var wsList: deskList || (function() {
        const base = wsBase;
        const inBlock = id => id > base && id <= base + 10;
        const used = mine.filter(w => w.toplevels && w.toplevels.values.length > 0).map(w => w.id);
        const out = [];
        for (let i = 1; i <= wsShown; i++) out.push({ id: base + i, guest: false });
        const guests = used.concat([activeWs]).filter(id => id > 0 && !inBlock(id));
        for (const id of [...new Set(guests)].sort((a, b) => a - b)) out.push({ id: id, guest: true });
        return out;
    })()
    readonly property var others: {
        if (Island.desktops || !win.modelData) return [];
        const out = [];
        for (const s of Quickshell.screens) {
            if (!s || s.name === win.screenName) continue;
            const hm = Hyprland.monitorFor(s);
            if (!hm) continue;
            const act = hm.activeWorkspace ? hm.activeWorkspace.id : 0;
            const list = Hyprland.workspaces.values
                .filter(w => w.id > 0 && w.monitor === hm && (w.id === act || (w.toplevels && w.toplevels.values.length > 0)))
                .sort((a, b) => a.id - b.id)
                .map(w => ({ id: w.id, on: w.id === act, windows: w.toplevels ? w.toplevels.values.length : 0 }));
            if (!list.length) continue;
            const make = ((hm.lastIpcObject || {}).make || "").split(" ")[0];
            out.push({ screen: s.name, label: s.name.startsWith("eDP") ? "Laptop" : (make || s.name), x: s.x, left: s.x < win.modelData.x, list: list });
        }
        return out.sort((a, b) => a.x - b.x);
    }
}
