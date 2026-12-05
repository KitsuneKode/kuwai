// @ts-check

/** @typedef {"all" | "workspace" | "app"} Scope */
/** @typedef {{ scope: Scope, dir: 1 | -1 }} Press */
/** @typedef {{ kind: "open" | "step" | "rescope", scope: Scope, dir: 1 | -1 }} Move */

/** @type {Readonly<Record<string, Press>>} */
export const PRESSES = Object.freeze({
    next: { scope: "all", dir: 1 },
    prev: { scope: "all", dir: -1 },
    ws: { scope: "workspace", dir: 1 },
    "ws-prev": { scope: "workspace", dir: -1 },
    app: { scope: "app", dir: 1 },
    "app-prev": { scope: "app", dir: -1 },
});

/** @param {string} key @returns {Press | null} */
export function pressOf(key) {
    return Object.prototype.hasOwnProperty.call(PRESSES, key) ? PRESSES[key] : null;
}

/** @param {boolean} active @param {Scope} current @param {string} key @returns {Move | null} */
export function move(active, current, key) {
    const p = pressOf(key);
    if (!p) return null;
    if (!active) return { kind: "open", scope: p.scope, dir: p.dir };
    if (p.scope === current) return { kind: "step", scope: p.scope, dir: p.dir };
    return { kind: "rescope", scope: p.scope, dir: p.dir };
}

/** @param {boolean} appOnly @param {boolean} workspaceOnly @returns {Scope} */
export function scopeOf(appOnly, workspaceOnly) {
    return workspaceOnly ? "workspace" : appOnly ? "app" : "all";
}

/**
 * @template T
 * @param {T[]} windows
 * @param {{ scope: Scope, appClass?: string, workspaceId?: number | null, classOf: (t: T) => string, workspaceOf: (t: T) => number | null }} how
 * @returns {T[]}
 */
export function within(windows, how) {
    if (how.scope === "app") return how.appClass ? windows.filter(t => how.classOf(t) === how.appClass) : windows;
    if (how.scope === "workspace") {
        const id = how.workspaceId;
        return id === null || id === undefined ? [] : windows.filter(t => how.workspaceOf(t) === id);
    }
    return windows;
}

/**
 * @template T
 * @param {T[]} windows
 * @param {string[]} mru
 * @param {(t: T) => string} addressOf
 * @returns {T[]}
 */
export function byRecent(windows, mru, addressOf) {
    const rank = (/** @type {T} */ t) => { const i = mru.indexOf(addressOf(t)); return i < 0 ? 1e6 : i; };
    return windows.map((t, at) => ({ t, at, r: rank(t) })).sort((a, b) => a.r - b.r || a.at - b.at).map(x => x.t);
}

/** @param {number} count @param {number} dir @param {number} [current] @returns {number} */
export function openAt(count, dir, current = 0) {
    if (count < 1) return 0;
    if (current < 0 || current >= count) return dir > 0 ? 0 : count - 1;
    return count > 1 ? (current + dir + count) % count : current;
}

/** @param {string[]} addresses @param {string} kept @param {number} dir @param {string} [focused] @returns {number} */
export function rescopedAt(addresses, kept, dir, focused) {
    const i = kept && !(kept === focused && addresses.length > 1) ? addresses.indexOf(kept) : -1;
    return i >= 0 ? i : openAt(addresses.length, dir, focused === undefined ? 0 : addresses.indexOf(focused));
}

/** @param {number} count @returns {boolean} */
export function worthShowing(count) {
    return count > 1;
}
