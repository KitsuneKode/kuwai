// @ts-check
import { bytes } from "./sizes.mjs";

export const SOON_DAYS = 21;
export const LOUD_PCT = 92;
export const GLYPH = "\u{f02ca}";

/** @typedef {{ mount: string, name: string, total: number, used: number, free: number, pct: number, limit: number | null, perWeek: number, days: number | null, state: string }} Disk */

/** @param {unknown} n */
function count(n) {
    const v = Number(n);
    return isFinite(v) && v > 0 ? v : 0;
}

/** @param {unknown} n */
function maybe(n) {
    if (n === null || n === undefined || n === "") return null;
    const v = Number(n);
    return isFinite(v) && v >= 0 ? Math.round(v) : null;
}

/**
 * @param {number} pct
 * @param {number | null} limit
 * @param {number | null} days
 */
export function stateOf(pct, limit, days) {
    if (limit === null) return "unknown";
    if (pct >= limit) return "over";
    if (days !== null && days < SOON_DAYS) return "soon";
    return "ok";
}

/**
 * @param {unknown} list
 * @returns {Disk[]}
 */
export function rows(list) {
    const src = Array.isArray(list) ? list : [];
    const out = [];
    for (const d of src) {
        if (!d || typeof d.mount !== "string" || d.mount === "" || !count(d.total)) continue;
        const pct = Math.min(100, maybe(d.pct) ?? 0);
        const limit = maybe(d.limit);
        const days = maybe(d.days);
        out.push({
            mount: d.mount,
            name: typeof d.name === "string" && d.name !== "" ? d.name : d.mount,
            total: count(d.total),
            used: count(d.used),
            free: count(d.free),
            pct,
            limit,
            perWeek: count(d.perWeek),
            days,
            state: stateOf(pct, limit, days),
        });
    }
    return out;
}

/** @param {number} n */
function inDays(n) {
    return n <= 1 ? "a day" : n + " days";
}

/** @param {Disk} d */
export function pace(d) {
    if (d.limit === null) return "";
    if (d.state === "over") return "Over its " + d.limit + "% limit";
    if (d.days !== null) return "At its " + d.limit + "% limit in " + inDays(d.days);
    return "Steady · limit " + d.limit + "%";
}

/** @param {Disk} d */
export function growth(d) {
    return d.perWeek > 0 ? "+" + bytes(d.perWeek) + " a week" : "";
}

/** @param {Disk} d */
export function line(d) {
    return [pace(d), growth(d), bytes(d.free) + " free"].filter(s => s !== "").join(" · ");
}

/** @param {unknown} list */
export function needsLook(list) {
    return rows(list).some(d => d.state === "over" || d.state === "soon");
}

/**
 * @param {unknown} list
 * @param {{ mount: string, use: number }[] | null | undefined} loud
 */
export function notices(list, loud) {
    const shouting = new Set((loud || []).filter(d => d && d.use >= LOUD_PCT).map(d => d.mount));
    const out = [];
    for (const d of rows(list)) {
        if (shouting.has(d.mount)) continue;
        if (d.state === "over") {
            out.push({ id: "disk-trend:" + d.mount, level: "warn", quiet: true, glyph: GLYPH, panel: "cleanup",
                       title: d.name + " disk at " + d.pct + "%, over its " + d.limit + "% limit",
                       detail: [growth(d), bytes(d.free) + " free"].filter(s => s !== "").join(" · ") });
        } else if (d.state === "soon" && d.days !== null) {
            out.push({ id: "disk-trend:" + d.mount, level: "warn", quiet: true, glyph: GLYPH, panel: "cleanup",
                       title: d.name + " disk reaches its limit in " + inDays(d.days),
                       detail: [d.pct + "% now", growth(d)].filter(s => s !== "").join(" · ") });
        }
    }
    return out;
}
