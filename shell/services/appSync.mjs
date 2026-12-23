// @ts-check

/**
 * @typedef {{ id: string, name: string, installed?: boolean, enabled?: boolean, follows?: string[], needsRestart?: boolean, restartNote?: string, leftAlone?: string[] }} SyncApp
 */

/**
 * @param {unknown} apps
 * @returns {SyncApp[]}
 */
export function visibleApps(apps) {
    if (!Array.isArray(apps)) return [];
    /** @type {SyncApp[]} */
    const out = [];
    for (const item of apps) {
        if (!item || typeof item !== "object") continue;
        const id = typeof item.id === "string" ? item.id.trim() : "";
        const name = typeof item.name === "string" ? item.name.trim() : "";
        if (!id || !name || item.installed === false) continue;
        out.push({
            id,
            name,
            installed: true,
            enabled: item.enabled !== false,
            follows: Array.isArray(item.follows) ? item.follows.map(String).filter(Boolean) : [],
            needsRestart: Boolean(item.needsRestart),
            restartNote: typeof item.restartNote === "string" ? item.restartNote : "",
            leftAlone: Array.isArray(item.leftAlone) ? item.leftAlone.map(String).filter(Boolean) : [],
        });
    }
    return out;
}

/**
 * @param {string[] | undefined} follows
 * @returns {string}
 */
export function followsText(follows) {
    if (!Array.isArray(follows) || follows.length === 0) return "";
    const clean = follows.map(s => String(s || "").trim()).filter(Boolean);
    if (clean.length === 0) return "";
    const first = clean[0];
    const head = first.charAt(0).toUpperCase() + first.slice(1);
    return [head, ...clean.slice(1)].join(" · ");
}

/**
 * @param {SyncApp} app
 * @returns {string}
 */
export function rowDetail(app) {
    const what = followsText(app && app.follows);
    if (!app || app.enabled === false) return what ? "Off · " + what : "Off";
    if (app.leftAlone && app.leftAlone.length > 0) return "Its settings file is a link, so kuwai left it alone";
    return what;
}

/**
 * @param {unknown} apps
 * @returns {string}
 */
export function restartLine(apps) {
    const names = visibleApps(apps)
        .filter(a => a.enabled && a.needsRestart)
        .map(a => a.name);
    if (names.length === 0) return "";
    if (names.length === 1) return "Reopen " + names[0] + " to finish applying changes.";
    if (names.length === 2) return "Reopen " + names[0] + " and " + names[1] + " to finish applying changes.";
    return "Reopen " + names.slice(0, -1).join(", ") + " and " + names[names.length - 1] + " to finish applying changes.";
}

/**
 * @param {unknown} apps
 * @returns {number}
 */
export function enabledCount(apps) {
    return visibleApps(apps).filter(a => a.enabled).length;
}

/**
 * @param {unknown} apps
 * @param {string} id
 * @param {boolean} enabled
 * @returns {SyncApp[]}
 */
export function setEnabledLocal(apps, id, enabled) {
    return visibleApps(apps).map(a => (a.id === id ? Object.assign({}, a, { enabled: Boolean(enabled) }) : a));
}
