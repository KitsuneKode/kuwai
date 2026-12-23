/**
 * @param {{category?: string, app?: string}} item
 * @param {string[]} allowed
 * @param {boolean} muted
 */
export function gameInterrupt(item, allowed, muted) {
    if (muted) return false;
    return /^call(\.incoming)?$/i.test(item.category || "")
        || allowed.includes(String(item.app || "").trim().toLowerCase());
}

/**
 * @param {Array<{app: string, notification?: unknown, time: number, title: string, body: string, urgency: number}>} items
 * @param {{appName: string, summary: string, body: string, urgency: number, actions?: unknown[]}} n
 * @param {number} now
 */
export function steamTwin(items, n, now) {
    const steam = /^(steam|com\.valvesoftware\.steam)$/i;
    return steam.test(n.appName) && !n.actions?.length && items.some(i =>
        steam.test(i.app) && i.notification !== n && now - i.time < 2000
        && i.title === n.summary && i.body === n.body && i.urgency === n.urgency);
}

/**
 * @param {{ app?: string, name?: string }} game
 * @param {string} [entry]
 * @returns {string}
 */
export function gameName(game, entry) {
    const app = String(game.app || ""), title = String(game.name || "").trim();
    if (entry) return entry;
    if (title && title.toLowerCase() !== app) return title;
    if (/^steam_app_\d+$/.test(app)) return "Steam game";
    return app ? app[0].toUpperCase() + app.slice(1) : "";
}

/** @param {{ on?: boolean, choice?: string }} game @returns {string} */
export function gameState(game) {
    if (game.on) return game.choice === "on" ? "On every time you play this" : "Turned on by itself";
    return game.choice === "off" ? "Off for this game" : "Turn it on to play without interruptions";
}
