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
