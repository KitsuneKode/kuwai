// @ts-check

/**
 * @typedef {{ name?: unknown, description?: unknown, lastIpcObject?: unknown }} MonitorLike
 */

/** @param {unknown} desc @param {unknown} name @returns {string} */
export function identity(desc, name) {
    let d = typeof desc === "string" ? desc.trim() : "";
    const n = typeof name === "string" ? name.trim() : "";
    const suffix = " (" + n + ")";
    if (d && n && d.endsWith(suffix)) d = d.slice(0, -suffix.length).trim();
    return d;
}

/** @param {unknown} text @returns {Record<string, string>} */
export function parseScreens(text) {
    let raw;
    try { raw = JSON.parse(String(text || "")); } catch (e) { return {}; }
    const screens = raw && typeof raw === "object" && raw.screens && typeof raw.screens === "object" && !Array.isArray(raw.screens) ? raw.screens : {};
    /** @type {Record<string, string>} */
    const out = {};
    for (const k of Object.keys(screens)) {
        const v = screens[k];
        if (k.trim() && typeof v === "string" && v.trim()) out[k] = v.trim();
    }
    return out;
}

/** @param {unknown} m @returns {string} */
function descriptionOf(m) {
    if (!m || typeof m !== "object") return "";
    const o = /** @type {MonitorLike} */ (m);
    const ipc = o.lastIpcObject && typeof o.lastIpcObject === "object" ? /** @type {MonitorLike} */ (o.lastIpcObject) : null;
    if (ipc && typeof ipc.description === "string" && ipc.description.trim()) return ipc.description;
    return typeof o.description === "string" ? o.description : "";
}

/**
 * @typedef {{ wallSet: string, kuwai: string, lock: string, login: string }} WallLinks
 * @typedef {{ hasShell: boolean, wallpaper: string, lockWallpaper: string, loginWallpaper: string, wallpaperFile: string, lockWallpaperFile: string }} WallProbe
 */

/** @param {unknown} text @param {WallLinks} links @returns {WallProbe} */
export function readProbe(text, links) {
    const lines = String(text || "").split("\n");
    const has = (/** @type {string} */ w) => lines.indexOf(w) >= 0;
    const file = (/** @type {string} */ w) => {
        const hit = lines.find(l => l.startsWith(w + "="));
        const p = hit ? hit.slice(w.length + 1) : "";
        return p.startsWith("/") ? p : "";
    };
    const wallpaper = has("kuwai") ? links.kuwai : has("wall") ? links.wallSet : "";
    const lockWallpaper = has("lock") ? links.lock : wallpaper;
    const wallpaperFile = has("kuwai") ? file("kuwai") : has("wall") ? file("wall") : "";
    return {
        hasShell: has("shell"),
        wallpaper,
        lockWallpaper,
        loginWallpaper: has("login") ? links.login : lockWallpaper,
        wallpaperFile: wallpaperFile || wallpaper,
        lockWallpaperFile: has("lock") ? file("lock") || links.lock : ""
    };
}

/** @param {unknown[]} paths @returns {string[]} */
export function wallChain(...paths) {
    /** @type {string[]} */
    const out = [];
    for (const p of paths) {
        if (typeof p === "string" && p.trim() && out.indexOf(p) < 0) out.push(p);
    }
    return out;
}

/** @param {Record<string, string> | null | undefined} screens @param {ArrayLike<unknown> | null | undefined} monitors @param {unknown} screenName @param {string} fallback @returns {string} */
export function wallFor(screens, monitors, screenName, fallback) {
    const name = typeof screenName === "string" ? screenName.trim() : "";
    if (!name || !screens || typeof screens !== "object") return fallback;
    const list = monitors ? Array.from(monitors) : [];
    const m = list.find(x => !!x && typeof x === "object" && String(/** @type {MonitorLike} */ (x).name || "") === name);
    const desc = descriptionOf(m);
    const keys = [identity(desc, name), desc.trim(), name];
    for (const k of keys) if (k && Object.prototype.hasOwnProperty.call(screens, k)) return screens[k];
    return fallback;
}

/**
 * A file's URL: a name with a # or ? in it is still the file.
 * @param {string} path
 * @returns {string}
 */
export function fileUrl(path) {
    const p = String(path || "");
    if (p === "") return "";
    return "file://" + encodeURI(p).replace(/#/g, "%23").replace(/\?/g, "%3F");
}
