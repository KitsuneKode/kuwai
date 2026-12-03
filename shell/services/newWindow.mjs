// @ts-check

const NEVER_FOCUSED = /^(xwaylandvideobridge|plasma-changeicons)$/;

/** @param {string} data */
export function parseOpen(data) {
    const parts = String(data || "").split(",");
    return { address: parts[0] || "", workspace: parts[1] || "", cls: parts[2] || "", title: parts.slice(3).join(",") };
}

/**
 * @param {string} data
 * @param {string[]} shown
 */
export function takesKeyboard(data, shown) {
    const w = parseOpen(data);
    if (!/^[0-9a-f]+$/i.test(w.address)) return "";
    if (!w.cls && !w.title) return "";
    if (NEVER_FOCUSED.test(w.cls)) return "";
    if (/^jetbrains-/.test(w.cls) && /^(splash|win.*)$/.test(w.title)) return "";
    if (!shown.includes(w.workspace)) return "";
    return w.address;
}

/**
 * @param {string} data
 * @param {string[]} shown
 * @param {boolean} launched
 * @param {boolean} keyless
 */
export function follows(data, shown, launched, keyless) {
    if (launched) {
        const address = parseOpen(data).address;
        return /^[0-9a-f]+$/i.test(address) ? address : "";
    }
    return keyless ? "" : takesKeyboard(data, shown);
}
