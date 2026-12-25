// @ts-check

const GIVE = 20, EASE = 1.5;
/** @param {number} d */
export function resist(d) { return d / (EASE + Math.abs(d) / GIVE); }
/** @param {number} r */
function unresist(r) {
    const a = Math.min(Math.abs(r), GIVE * 0.95);
    return Math.sign(r) * EASE * a / (1 - a / GIVE);
}

/** @param {number} travel @param {number} room @param {number} back */
export function shown(travel, room, back) {
    const free = Math.max(-back, Math.min(room, travel));
    return free + resist(travel - free);
}

/** @param {number} at @param {number} room @param {number} back */
export function travelOf(at, room, back) {
    const free = Math.max(-back, Math.min(room, at));
    return free + unresist(at - free);
}

/** @param {number} travel @param {number} v @param {number} line @param {number} backLine @param {number} flick */
export function lands(travel, v, line, backLine, flick) {
    const way = Math.sign(travel), need = way > 0 ? line : backLine, speed = v * way;
    if (!way || need === Infinity || speed <= -flick) return 0;
    return Math.abs(travel) >= need || speed > flick ? way : 0;
}
