// @ts-check

/** @typedef {{ gen: number, live: number, finger: boolean, restart: boolean }} Session */

/** @returns {Session} */
export function session() {
    return { gen: 0, live: 0, finger: false, restart: false };
}

/**
 * @param {Session} s
 * @param {boolean} finger
 */
export function begin(s, finger) {
    s.gen += 1;
    s.live = s.gen;
    s.finger = !!finger;
    s.restart = false;
    return s.gen;
}

/**
 * @param {Session} s
 * @param {boolean} split
 * @returns {"hold" | "switch"}
 */
export function submitDuring(s, split) {
    if (!s.live || !s.finger || !split) return "hold";
    s.live = 0;
    s.restart = true;
    return "switch";
}

/**
 * @param {Session} s
 * @param {boolean} active
 */
export function settled(s, active) {
    if (active || !s.restart) return false;
    s.restart = false;
    return true;
}

/** @param {Session} s */
export function current(s) {
    return s.live !== 0;
}

/**
 * @param {Session} s
 * @param {boolean} success
 * @returns {"stale" | "unlock" | "retry"}
 */
export function finish(s, success) {
    if (!s.live) return "stale";
    s.live = 0;
    return success === true ? "unlock" : "retry";
}
