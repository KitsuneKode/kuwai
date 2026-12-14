// @ts-check

/**
 * @typedef {{ id?: string, name?: string, startupClass?: string }} AppEntry
 * @typedef {{ id?: string, title?: string, tooltipTitle?: string }} TrayItem
 * @typedef {{ cls?: string, initialClass?: string }} AppWindow
 * @typedef {{ desktopEntry?: string, identity?: string, canRaise?: boolean }} MediaPlayer
 * @typedef {{ tray?: (TrayItem | null | undefined)[], windows?: (AppWindow | null | undefined)[], players?: (MediaPlayer | null | undefined)[] }} AppWorld
 */

/** @param {unknown} s @returns {string} */
export function norm(s) {
    return String(s || "").toLowerCase().replace(/[^a-z0-9]/g, "");
}

/** @param {AppEntry | null | undefined} entry @returns {string[]} */
export function entryKeys(entry) {
    const e = entry || {};
    const id = String(e.id || "").replace(/\.desktop$/i, "");
    const keys = [id, id.split(".").pop(), e.name, e.startupClass].map(norm).filter(k => k.length > 1);
    return Array.from(new Set(keys));
}

/** @param {TrayItem | null | undefined} item @returns {string[]} */
export function trayKeys(item) {
    const i = item || {};
    const id = String(i.id || "").replace(/[_-]?status[_-]?icon(?:[_-]?\d+)?$/i, "").replace(/[_-]?(?:tray|indicator|applet)(?:[_-]?\d+)?$/i, "");
    return Array.from(new Set([id, i.title, i.tooltipTitle].map(norm).filter(k => k.length > 1)));
}

/** @param {string[]} keys @param {string[]} others @returns {boolean} */
function hits(keys, others) {
    return others.some(k => keys.indexOf(k) >= 0);
}

/** @param {AppEntry | null | undefined} entry @param {(TrayItem | null | undefined)[] | null | undefined} items @returns {TrayItem | null} */
export function trayFor(entry, items) {
    const keys = entryKeys(entry);
    if (!keys.length) return null;
    return (items || []).find(i => i && hits(keys, trayKeys(i))) || null;
}

/** @param {AppEntry | null | undefined} entry @param {(AppWindow | null | undefined)[] | null | undefined} windows @returns {AppWindow | null} */
export function windowFor(entry, windows) {
    const keys = entryKeys(entry);
    if (!keys.length) return null;
    return (windows || []).find(w => w && hits(keys, [norm(w.cls), norm(w.initialClass)].filter(k => k.length > 1))) || null;
}

/** @param {AppEntry | null | undefined} entry @param {(MediaPlayer | null | undefined)[] | null | undefined} players @returns {MediaPlayer | null} */
export function playerFor(entry, players) {
    const keys = entryKeys(entry);
    if (!keys.length) return null;
    return (players || []).find(p => p && hits(keys, [norm(p.desktopEntry), norm(p.identity)].filter(k => k.length > 1))) || null;
}

/**
 * @param {AppEntry | null | undefined} entry
 * @param {AppWorld | null | undefined} world
 * @returns {{ how: "launch" } | { how: "focus", window: AppWindow } | { how: "tray", item: TrayItem } | { how: "raise", player: MediaPlayer }}
 */
export function bringBack(entry, world) {
    const w = world || {};
    if (entryKeys(entry).includes("obsidian")) {
        const notes = w.windows?.find(win => win && [win.cls, win.initialClass].some(c => /^(md\.obsidian\.)?obsidian$/i.test(c || "")));
        if (notes) return { how: "focus", window: notes };
    }
    const tray = trayFor(entry, w.tray);
    const player = playerFor(entry, w.players);
    if (!tray && !player) return { how: "launch" };
    const win = windowFor(entry, w.windows);
    if (win) return tray ? { how: "focus", window: win } : { how: "launch" };
    if (tray) return { how: "tray", item: tray };
    if (player && player.canRaise) return { how: "raise", player: player };
    return { how: "launch" };
}
