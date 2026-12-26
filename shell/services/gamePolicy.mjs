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

/** @param {number} code @param {string} reply @returns {{ line: string, detail: string, notify: boolean }} */
export function clipWords(code, reply) {
    if (code === 0 && reply === "silent") return { line: "Clip saved without sound", detail: "The game wasn’t playing any sound when the recording started.", notify: true };
    if (code === 0) return { line: "Clip saved in Videos, Recordings", detail: "", notify: false };
    if (code === 4) return { line: "Couldn’t record the game", detail: "Screen recording isn’t installed. Add gpu-screen-recorder in System, Packages.", notify: true };
    if (code === 1) return { line: "Nothing was recorded", detail: "The game wasn’t in front any more.", notify: true };
    return { line: "Couldn’t record the game", detail: "The recording didn’t work, so nothing was saved. Try again.", notify: true };
}

/** @param {number} code @returns {{ line: string, detail: string, notify: boolean }} */
export function shotWords(code) {
    return code === 0 ? { line: "Screenshot saved in Pictures, Screenshots", detail: "", notify: false }
        : { line: "Couldn’t take the screenshot", detail: "Nothing was saved. Try again with the game in front.", notify: true };
}
