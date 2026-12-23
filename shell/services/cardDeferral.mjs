// @ts-check

/**
 * @typedef {"alarm" | "otp" | "failed" | "output" | "device" | "normal"} CardClass
 * @typedef {{ key: string, cls: CardClass, at: number, ms: number, sticky: boolean, payload: any }} Held
 * @typedef {{ authShowing?: boolean, panelOpen?: boolean, centerOpen?: boolean, away?: boolean }} Cover
 * @typedef {{ key?: string, kind?: string, sticky?: boolean, critical?: boolean, failed?: boolean, link?: string, gone?: boolean }} CardLike
 */

export const STALE_MS = 90000;
export const MAX_HELD = 4;
export const READ_MS = 5000;

/** @type {Readonly<Record<CardClass, number>>} */
export const PRIORITY = Object.freeze({ alarm: 0, otp: 1, failed: 1, output: 2, device: 2, normal: 3 });

const TOLD = ["alarm", "reminder", "timer"];

/** @param {Cover | null | undefined} c @returns {boolean} */
export function obscured(c) {
    return !!c && (!!c.authShowing || !!c.panelOpen || !!c.centerOpen || !!c.away);
}

/** @param {CardLike | null | undefined} card @returns {CardClass} */
export function classOfCard(card) {
    if (!card) return "normal";
    const kind = String(card.kind || "");
    const key = String(card.key || "");
    if (card.critical || TOLD.indexOf(kind) >= 0) return "alarm";
    if (card.failed) return "failed";
    if (kind === "output") return "output";
    if (kind === "power" || key === "power" || !!card.link || /^(?:bt|usb|drive|display|output|input|hdr):/.test(key)) return "device";
    return "normal";
}

/** @param {{ critical?: boolean } | null | undefined} item @param {boolean} code @returns {CardClass} */
export function classOfPeek(item, code) {
    if (item && item.critical) return "alarm";
    return code ? "otp" : "normal";
}

/** @param {CardClass} cls @returns {number} */
export function priorityOf(cls) {
    return cls in PRIORITY ? PRIORITY[cls] : PRIORITY.normal;
}

/**
 * @param {string} key @param {CardClass} cls @param {number} at @param {number} ms @param {any} payload @param {boolean} [sticky]
 * @returns {Held}
 */
export function entry(key, cls, at, ms, payload, sticky) {
    return { key: String(key || ""), cls: cls, at: Number(at) || 0, ms: Number(ms) || 0, sticky: !!sticky, payload: payload };
}

/** @param {Held} e @param {number} now @returns {boolean} */
export function isStale(e, now) {
    return !e.sticky && now - e.at > STALE_MS;
}

/** @param {number} now @param {number} awaySince @returns {number} */
export function judgedAt(now, awaySince) {
    return awaySince > 0 ? Math.min(now, awaySince) : now;
}

/** @param {Held} a @param {Held} b @returns {number} */
function byUrgency(a, b) {
    return priorityOf(a.cls) - priorityOf(b.cls) || a.at - b.at;
}

/** @param {ReadonlyArray<Held>} list @param {number} now @returns {Held[]} */
export function fresh(list, now) {
    return (list || []).filter(e => !isStale(e, now));
}

/** @param {ReadonlyArray<Held>} list @returns {Held[]} */
export function order(list) {
    return (list || []).slice().sort(byUrgency);
}

/**
 * @param {ReadonlyArray<Held>} queue @param {Held} e @param {number} now @param {number} [max]
 * @returns {Held[]}
 */
export function hold(queue, e, now, max) {
    const keep = fresh(queue, now).filter(q => !e.key || q.key !== e.key);
    return order(keep.concat([e])).slice(0, max || MAX_HELD);
}

/** @param {ReadonlyArray<Held>} queue @param {number} now @returns {{ next: Held | null, rest: Held[] }} */
export function release(queue, now) {
    const q = order(fresh(queue, now));
    return { next: q.length ? q[0] : null, rest: q.slice(1) };
}

/**
 * @param {Held | null} current @param {ReadonlyArray<Held>} queue @param {number} now @param {number} [max]
 * @returns {{ show: Held | null, rest: Held[] }}
 */
export function resume(current, queue, now, max) {
    const all = order(fresh((current ? [current] : []).concat(queue || []), now));
    return { show: all.length ? all[0] : null, rest: all.slice(1, 1 + (max || MAX_HELD)) };
}

/** @param {CardLike | null | undefined} card @returns {boolean} */
export function keeps(card) {
    return !!card && (!!card.sticky || !!card.failed);
}

/**
 * @template {{ level?: string }} T
 * @param {T | null | undefined} now @param {T} next
 * @returns {T}
 */
export function louder(now, next) {
    return now && now.level === "crit" && next.level !== "crit" ? now : next;
}

/**
 * @param {{level?: string} | null | undefined} banner @param {boolean} asked
 * @returns {boolean}
 */
export function yields(banner, asked) {
    return !!banner && banner.level !== "crit" && asked;
}

/** @param {number} ms @returns {number} */
export function dwell(ms) {
    return Math.max(Number(ms) || 0, READ_MS);
}
