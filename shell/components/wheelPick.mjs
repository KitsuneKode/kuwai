// @ts-check

export const STEP_DEG = 20;
export const PROJECT_S = 0.28;
export const MAX_FLING_ROWS = 24;
export const RUBBER = 0.35;
export const NOTCH = 120;

/** @param {number} i @param {number} n @returns {number} */
export function wrap(i, n) {
    if (n <= 0) return 0;
    return ((Math.round(i) % n) + n) % n;
}

/** @param {number} offset @param {number} n @param {boolean} loop @returns {number} */
export function indexAt(offset, n, loop) {
    if (n <= 0) return 0;
    if (loop) return wrap(offset, n);
    return Math.max(0, Math.min(n - 1, Math.round(offset)));
}

/** @param {number} i @param {number} offset @param {number} n @param {boolean} loop @returns {number} */
export function delta(i, offset, n, loop) {
    const d = i - offset;
    if (!loop || n <= 0) return d;
    return d - n * Math.round(d / n);
}

/** @param {number} value @param {number} offset @param {number} n @param {boolean} loop @returns {number} */
export function offsetFor(value, offset, n, loop) {
    if (!loop) return Math.max(0, Math.min(n - 1, value));
    return offset + delta(wrap(value, n), offset, n, loop);
}

/** @param {number} raw @param {number} n @param {boolean} loop @returns {number} */
export function rubber(raw, n, loop) {
    if (loop || n <= 0) return raw;
    const lo = 0, hi = n - 1;
    const damp = (/** @type {number} */ over) => (1 - 1 / (over * RUBBER + 1)) / RUBBER;
    if (raw < lo) return lo - damp(lo - raw);
    if (raw > hi) return hi + damp(raw - hi);
    return raw;
}

/** @param {number} offset @param {number} velocity @param {number} n @param {boolean} loop @returns {number} */
export function release(offset, velocity, n, loop) {
    const fling = Math.max(-MAX_FLING_ROWS, Math.min(MAX_FLING_ROWS, velocity * PROJECT_S));
    const target = Math.round(offset + fling);
    if (loop) return target;
    return Math.max(0, Math.min(n - 1, target));
}

/** @param {number} offset @param {number} by @param {number} n @param {boolean} loop @returns {number} */
export function stepBy(offset, by, n, loop) {
    const target = Math.round(offset) + by;
    if (loop) return target;
    return Math.max(0, Math.min(n - 1, target));
}

/** @param {number} acc @param {number} angle @returns {{ rows: number, acc: number }} */
export function notches(acc, angle) {
    const total = acc + angle;
    const rows = Math.trunc(total / NOTCH) + 0;
    return { rows, acc: total - rows * NOTCH };
}

/**
 * @param {number} d @param {number} rowH @param {number} [rows]
 * @returns {{ y: number, scale: number, opacity: number, shown: boolean }}
 */
export function rowLook(d, rowH, rows) {
    const rad = Math.PI / 180;
    const theta = d * STEP_DEG;
    if (Math.abs(theta) >= 90) return { y: Math.sign(d) * rowH / (STEP_DEG * rad), scale: 0, opacity: 0, shown: false };
    const r = rowH / (STEP_DEG * rad);
    const c = Math.cos(theta * rad);
    const y = r * Math.sin(theta * rad);
    const edge = Math.max(0, Math.min(1, ((rows || 5) * rowH / 2 - Math.abs(y)) / (rowH * 0.6)));
    const opacity = Math.max(0, Math.min(1, Math.pow(c, 3) * edge));
    return { y, scale: c, opacity, shown: opacity > 0.01 };
}

/** @param {number} offset @param {number} span @returns {number[]} */
export function slots(offset, span) {
    const base = Math.round(offset);
    const out = [];
    for (let k = -span; k <= span; k++) out.push(base + k);
    return out;
}
