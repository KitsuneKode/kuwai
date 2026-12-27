// @ts-check

export const POMO_ROUNDS = 4;
export const POMO_WORK = 25 * 60;
export const POMO_BREAK = 5 * 60;
export const POMO_LONG = 15 * 60;
export const PRESETS = [60, 300, 600, 1500];

export function tickDelay(end = 0, now = 0, offLimit = 0) {
    return offLimit > 0 ? Math.max(1, Math.min(offLimit, Math.ceil(end - now))) : 250;
}

/**
 * @typedef {{ round: number, phase: "work" | "break" }} Pomo
 * @typedef {{ id: number, label: string, start: number, end: number, pausedAt?: number, pomo?: Pomo }} Timer
 */

/** @param {unknown} input @returns {number} */
export function parse(input) {
    const s = String(input || "").trim().toLowerCase();
    const m = /^(\d+):(\d{1,2})$/.exec(s);
    if (m) return +m[1] * 60 + +m[2];
    if (/^\d+(\.\d+)?$/.test(s)) return Math.round(+s * 60);
    let total = 0, any = false;
    const rx = /(\d+(?:\.\d+)?)\s*(h|hr|hrs|hours?|m|min|mins|minutes?|s|sec|secs|seconds?)/g;
    for (let r = rx.exec(s); r; r = rx.exec(s)) {
        any = true;
        const u = r[2][0];
        total += +r[1] * (u === "h" ? 3600 : u === "m" ? 60 : 1);
    }
    return any ? Math.round(total) : 0;
}

/** @param {number} secs @returns {string} */
export function label(secs) {
    const h = Math.floor(secs / 3600), m = Math.round(secs % 3600 / 60);
    return h ? h + " h" + (m ? " " + m + " min" : "") : secs >= 60 ? Math.round(secs / 60) + " min" : secs + " s";
}

/** @param {number} secs @returns {string} */
export function clock(secs) {
    const s = Math.ceil(Math.max(0, secs)), h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), ss = String(s % 60).padStart(2, "0");
    return h ? h + ":" + String(m).padStart(2, "0") + ":" + ss : m + ":" + ss;
}

/** @param {number} h @param {number} m @param {number} s @returns {number} */
export function fromParts(h, m, s) {
    return Math.max(0, Math.round(h) * 3600 + Math.round(m) * 60 + Math.round(s));
}

/** @param {number} secs @returns {{ h: number, m: number, s: number }} */
export function toParts(secs) {
    const t = Math.max(0, Math.round(secs));
    return { h: Math.floor(t / 3600), m: Math.floor(t % 3600 / 60), s: t % 60 };
}

/** @param {Timer | null | undefined} t @param {number} now @returns {number} */
export function remaining(t, now) {
    if (!t) return 0;
    return Math.max(0, (t.end - (t.pausedAt || now)) / 1000);
}

/** @param {Timer | null | undefined} t @param {number} now @returns {number} */
export function fraction(t, now) {
    if (!t) return 0;
    return Math.max(0, Math.min(1, remaining(t, now) * 1000 / Math.max(1, t.end - t.start)));
}

/** @param {Timer[]} list @returns {Timer[]} */
export function order(list) {
    return list.slice().sort((a, b) => (a.pausedAt ? 1 : 0) - (b.pausedAt ? 1 : 0) || a.end - b.end);
}

/** @param {Timer[]} list @param {number} id @param {(t: Timer) => Timer} fn @returns {Timer[]} */
function change(list, id, fn) {
    return order(list.map(t => t.id === id ? fn(t) : t));
}

/** @param {Timer[]} list @param {number} id @param {number} now @returns {Timer[]} */
export function pause(list, id, now) {
    return change(list, id, t => t.pausedAt ? t : Object.assign({}, t, { pausedAt: now }));
}

/** @param {Timer[]} list @param {number} id @param {number} now @returns {Timer[]} */
export function resume(list, id, now) {
    return change(list, id, t => {
        if (!t.pausedAt) return t;
        const shift = now - t.pausedAt;
        const out = Object.assign({}, t, { start: t.start + shift, end: t.end + shift });
        delete out.pausedAt;
        return out;
    });
}

/** @param {Timer[]} list @param {number} id @param {number} secs @returns {Timer[]} */
export function extend(list, id, secs) {
    return change(list, id, t => Object.assign({}, t, { end: t.end + secs * 1000 }));
}

/** @param {Timer[]} list @param {number} now @returns {{ done: Timer[], left: Timer[] }} */
export function due(list, now) {
    /** @type {Timer[]} */ const done = [];
    /** @type {Timer[]} */ const left = [];
    for (const t of list) (!t.pausedAt && t.end <= now ? done : left).push(t);
    return { done, left };
}

/** @param {number} round @param {"work" | "break"} phase @returns {{ secs: number, name: string }} */
export function pomoStep(round, phase) {
    if (phase === "work") return { secs: POMO_WORK, name: "Focus " + round + "/" + POMO_ROUNDS };
    return round === POMO_ROUNDS ? { secs: POMO_LONG, name: "Long break" } : { secs: POMO_BREAK, name: "Break" };
}

/** @param {Pomo} p @returns {Pomo} */
export function pomoNext(p) {
    if (p.phase === "work") return { round: p.round, phase: "break" };
    return { round: p.round === POMO_ROUNDS ? 1 : p.round + 1, phase: "work" };
}

/** @param {Pomo} p @returns {string} */
export function pomoPhaseName(p) {
    if (p.phase === "work") return "Focus";
    return p.round === POMO_ROUNDS ? "Long break" : "Break";
}
