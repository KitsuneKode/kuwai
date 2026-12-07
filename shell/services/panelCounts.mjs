// @ts-check

/**
 * How often each panel opened, per ISO week, so a surface nobody opens can
 * be found and cut. Local only: ~/.local/state/kuwai/panels.json.
 * @typedef {Record<string, Record<string, number>>} Counts week ("2026-W49") → panel → opens
 */

export const KEEP_WEEKS = 8;

/** @param {number} now @returns {string} */
export function weekOf(now) {
    const d = new Date(now);
    const t = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()));
    const day = t.getUTCDay() || 7;
    t.setUTCDate(t.getUTCDate() + 4 - day);
    const yearStart = Date.UTC(t.getUTCFullYear(), 0, 1);
    const week = Math.ceil(((t.getTime() - yearStart) / 86400000 + 1) / 7);
    return t.getUTCFullYear() + "-W" + String(week).padStart(2, "0");
}

/** @param {unknown} counts @returns {Counts} */
export function clean(counts) {
    /** @type {Counts} */
    const out = {};
    if (!counts || typeof counts !== "object" || Array.isArray(counts)) return out;
    for (const [w, by] of Object.entries(counts)) {
        if (!/^\d{4}-W\d{2}$/.test(w) || !by || typeof by !== "object") continue;
        /** @type {Record<string, number>} */
        const row = {};
        for (const [p, n] of Object.entries(by)) if (typeof n === "number" && n > 0 && isFinite(n)) row[p] = Math.floor(n);
        out[w] = row;
    }
    return out;
}

/** @param {unknown} counts @param {string} panel @param {number} now @returns {Counts} */
export function bump(counts, panel, now) {
    const c = clean(counts);
    if (!panel) return c;
    const w = weekOf(now);
    const row = Object.assign({}, c[w] || {});
    row[panel] = (row[panel] || 0) + 1;
    c[w] = row;
    const weeks = Object.keys(c).sort().reverse().slice(0, KEEP_WEEKS);
    /** @type {Counts} */
    const out = {};
    for (const k of weeks) out[k] = c[k];
    return out;
}

/** @param {unknown} counts @param {number} now @returns {Record<string, number>} */
export function weekly(counts, now) {
    return Object.assign({}, clean(counts)[weekOf(now)] || {});
}
