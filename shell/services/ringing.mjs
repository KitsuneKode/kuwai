// @ts-check

export const SOUNDS = "/usr/share/sounds/freedesktop/stereo/";

/** @typedef {"alarm" | "timer" | "phase"} RingKind */
/** @typedef {{ kind: RingKind, path: string, volume: number, times: number, gapMs: number }} RingPlan */

/** @type {Record<RingKind, { file: string, loud: number, quiet: number, times: number, gapMs: number, rank: number }>} */
const KINDS = {
    alarm: { file: "alarm-clock-elapsed.oga", loud: 1, quiet: 0.45, times: -1, gapMs: 600, rank: 3 },
    timer: { file: "alarm-clock-elapsed.oga", loud: 0.85, quiet: 0.35, times: 1, gapMs: 0, rank: 2 },
    phase: { file: "complete.oga", loud: 0.75, quiet: 0.3, times: 2, gapMs: 250, rank: 1 },
};

export const SCRIPT = [
    '[ -r "$1" ] || exit 0',
    'if command -v pw-play >/dev/null 2>&1; then exec pw-play --volume "$2" "$1"; fi',
    'if command -v paplay >/dev/null 2>&1; then exec paplay --volume="$3" "$1"; fi',
    'exit 0',
].join("\n");

/** @param {string} kind @returns {boolean} */
export function known(kind) {
    return Object.prototype.hasOwnProperty.call(KINDS, kind);
}

/** @param {RingKind} kind @param {boolean} quiet @param {string} [dir] @returns {RingPlan} */
export function plan(kind, quiet, dir) {
    const k = KINDS[kind];
    return { kind, path: (dir || SOUNDS) + k.file, volume: quiet ? k.quiet : k.loud, times: k.times, gapMs: k.gapMs };
}

/** @param {RingPlan} p @returns {string[]} */
export function argv(p) {
    return ["sh", "-c", SCRIPT, "ring", p.path, p.volume.toFixed(2), String(Math.round(p.volume * 65536))];
}

/** @param {string} current @param {string} incoming @returns {boolean} */
export function yields(current, incoming) {
    if (!current || !known(current)) return true;
    if (!known(incoming)) return false;
    return KINDS[/** @type {RingKind} */ (incoming)].rank >= KINDS[/** @type {RingKind} */ (current)].rank;
}

/** @param {number} left @returns {{ again: boolean, left: number }} */
export function after(left) {
    if (left < 0) return { again: true, left };
    const rest = left - 1;
    return { again: rest > 0, left: rest };
}
