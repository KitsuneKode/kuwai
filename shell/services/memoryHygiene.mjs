// @ts-check

export const GC_MIN_GAP_MS = 10 * 60 * 1000;
export const GC_SETTLE_MS = 60 * 1000;
export const FILE_INFO_CAP = 60;
export const SNOOZED_CAP = 50;
export const ACTIVE_GC_IDLE_S = 45;
export const ACTIVE_GC_GAP_MS = 15 * 60 * 1000;
export const LAUNCHER_READY_MS = 40 * 1000;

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
 * @param {{ idle: boolean, busy?: boolean, lastGcAt: number, now: number }} s
 * @returns {boolean}
 */
export function activeGcDue(s) {
    if (!s.idle || s.busy) return false;
    return !(s.lastGcAt > 0) || s.now - s.lastGcAt >= ACTIVE_GC_GAP_MS;
}

/**
 * @param {{ panel: string, away: boolean, met: boolean }} s
 * @returns {boolean}
 */
export function launcherDue(s) { return !s.met && !s.away && s.panel === ""; }

/** @param {number} waiting @returns {boolean} */
export function snoozeFits(waiting) { return Math.max(0, Number(waiting) || 0) < SNOOZED_CAP; }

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

/**
 * @template T
 * @param {Record<string, T>} map
 * @param {string} key
 * @param {T} value
 * @param {string[]} live
 * @param {number} cap
 * @returns {Record<string, T>}
 */
export function putCapped(map, key, value, live, cap) {
    const out = /** @type {Record<string, T>} */ (Object.assign({}, map, { [key]: value }));
    const keys = Object.keys(out);
    const room = Math.max(1, Math.floor(Number(cap) || 0));
    if (keys.length <= room) return out;
    const rank = /** @type {Record<string, number>} */ ({});
    for (let i = 0; i < live.length; i++) if (rank[live[i]] === undefined) rank[live[i]] = i;
    const order = (/** @type {string} */ k) => rank[k] === undefined ? live.length : rank[k];
    const kept = /** @type {Record<string, T>} */ ({});
    for (const k of keys.filter(k => k !== key).sort((a, b) => order(a) - order(b)).slice(0, room - 1)) kept[k] = out[k];
    kept[key] = value;
    return kept;
}
