// @ts-check

export const FRESH_MS = 40;
export const TAIL_FROM_MS = 80;
export const TAIL_TO_MS = 180;
export const FRESH_RATIO = 1.3;
export const SETTLED_RATIO = 0.85;
export const MIN_DELTA = 3;
export const KEEP_MS = 200;

/**
 * @typedef {{ t: number, d: number }} Sample
 * @typedef {{ samples: Sample[], armed: boolean, tail: boolean, acc: number }} Flick
 */

/** @returns {Flick} */
export function rest() {
    return { samples: [], armed: true, tail: false, acc: 0 };
}

/** @param {Sample[]} samples @param {number} now @param {number} from @param {number} to @returns {number} */
function mean(samples, now, from, to) {
    let n = 0, sum = 0;
    for (const s of samples) {
        const age = now - s.t;
        if (age >= from && age < to) { n++; sum += s.d; }
    }
    return n ? sum / n : 0;
}

/**
 * One touchpad wheel event. A flick steps once; its momentum never steps again, and a new flick
 * while that momentum still decays is seen by its rise (the last 40 ms against 80–180 ms ago).
 * @param {Flick} state @param {number} t ms @param {number} dy the event's delta @param {number} threshold
 * @returns {{ state: Flick, step: number }} step: -1, 0 or 1 (a positive delta steps back)
 */
export function feed(state, t, dy, threshold) {
    const samples = state.samples.filter(s => t - s.t <= KEEP_MS).concat([{ t, d: Math.abs(dy) }]);
    let armed = state.armed, tail = state.tail, acc = state.acc;
    if (!armed) {
        const fresh = mean(samples, t, 0, FRESH_MS);
        const before = mean(samples, t, TAIL_FROM_MS, TAIL_TO_MS);
        const ratio = before > 0 ? fresh / before : Infinity;
        if (!tail && ratio < SETTLED_RATIO) tail = true;
        else if (tail && Math.abs(dy) >= MIN_DELTA && ratio >= FRESH_RATIO) { armed = true; tail = false; acc = 0; }
    }
    let step = 0;
    if (armed) {
        acc += dy;
        if (Math.abs(acc) >= threshold) { step = acc > 0 ? -1 : 1; armed = false; tail = false; acc = 0; }
    }
    return { state: { samples, armed, tail, acc }, step };
}
