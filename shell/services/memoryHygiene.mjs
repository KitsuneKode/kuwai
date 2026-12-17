// @ts-check

export const GC_MIN_GAP_MS = 10 * 60 * 1000;
export const GC_SETTLE_MS = 60 * 1000;
export const FILE_INFO_CAP = 60;
export const SNOOZED_CAP = 50;

/**
 * @param {{ away: boolean, awaySince: number, lastGcAt: number, now: number, busy?: boolean }} s
 * @returns {boolean}
 */
export function gcDue(s) {
    if (!s.away || s.busy || !(s.awaySince > 0)) return false;
    if (s.now - s.awaySince < GC_SETTLE_MS) return false;
    return !(s.lastGcAt > 0) || s.now - s.lastGcAt >= GC_MIN_GAP_MS;
}

/**
 * @template T
 * @param {T[]} list
 * @param {number} cap
 * @returns {{ kept: T[], dropped: T[] }}
 */
export function capOldest(list, cap) {
    const all = list || [];
    const over = Math.max(0, all.length - Math.max(0, cap));
    return over ? { kept: all.slice(over), dropped: all.slice(0, over) } : { kept: all, dropped: [] };
}

/**
 * @template T
 * @param {Record<string, T>} map
 * @param {string[]} live
 * @returns {Record<string, T>}
 */
export function keepLive(map, live) {
    const keys = Object.keys(map || {});
    const want = /** @type {Record<string, boolean>} */ ({});
    for (const k of live) want[k] = true;
    if (keys.every(k => want[k])) return map;
    const out = /** @type {Record<string, T>} */ ({});
    for (const k of keys) if (want[k]) out[k] = map[k];
    return out;
}
