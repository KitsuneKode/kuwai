export function norm(s) {
    return String(s || "").toLowerCase().replace(/[^a-z0-9]/g, "");
}

export function entryKeys(entry) {
    const e = entry || {};
    const id = String(e.id || "").replace(/\.desktop$/i, "");
    const keys = [id, id.split(".").pop(), e.name, e.startupClass].map(norm).filter(k => k.length > 1);
    return Array.from(new Set(keys));
}

export function trayKeys(item) {
    const i = item || {};
    const id = String(i.id || "").replace(/[_-]?status[_-]?icon(?:[_-]?\d+)?$/i, "").replace(/[_-]?(?:tray|indicator|applet)(?:[_-]?\d+)?$/i, "");
    return Array.from(new Set([id, i.title, i.tooltipTitle].map(norm).filter(k => k.length > 1)));
}

function hits(keys, others) {
    return others.some(k => keys.indexOf(k) >= 0);
}

export function trayFor(entry, items) {
    const keys = entryKeys(entry);
    if (!keys.length) return null;
    return (items || []).find(i => i && hits(keys, trayKeys(i))) || null;
}

export function windowFor(entry, windows) {
    const keys = entryKeys(entry);
    if (!keys.length) return null;
    return (windows || []).find(w => w && hits(keys, [norm(w.cls), norm(w.initialClass)].filter(k => k.length > 1))) || null;
}

export function playerFor(entry, players) {
    const keys = entryKeys(entry);
    if (!keys.length) return null;
    return (players || []).find(p => p && hits(keys, [norm(p.desktopEntry), norm(p.identity)].filter(k => k.length > 1))) || null;
}

export function bringBack(entry, world) {
    const w = world || {};
    const tray = trayFor(entry, w.tray);
    const player = playerFor(entry, w.players);
    if (!tray && !player) return { how: "launch" };
    const win = windowFor(entry, w.windows);
    if (win) return tray ? { how: "focus", window: win } : { how: "launch" };
    if (tray) return { how: "tray", item: tray };
    if (player && player.canRaise) return { how: "raise", player: player };
    return { how: "launch" };
}
