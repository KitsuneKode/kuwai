// @ts-check

/** @typedef {{ contentHeight: number, height: number, topMargin?: number, bottomMargin?: number, originY?: number }} View */

/** @param {number} v @param {number} lo @param {number} hi @returns {number} */
function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)); }

/** @param {View} f @returns {{ lo: number, hi: number }} */
export function range(f) {
    const lo = (f.originY || 0) - (f.topMargin || 0);
    const hi = (f.originY || 0) + f.contentHeight + (f.bottomMargin || 0) - f.height;
    return { lo, hi: Math.max(lo, hi) };
}

/** @param {number} frac @param {View} f @returns {number} */
export function contentYAt(frac, f) {
    const r = range(f);
    return r.lo + clamp(frac, 0, 1) * (r.hi - r.lo);
}

/** @param {number} startY @param {number} dy @param {number} span @param {View} f @returns {number} */
export function dragTo(startY, dy, span, f) {
    const r = range(f);
    if (span <= 0) return clamp(startY, r.lo, r.hi);
    return clamp(startY + dy / span * (r.hi - r.lo), r.lo, r.hi);
}

/** @param {number} y @param {number} barH @param {number} thumbH @returns {number} */
export function trackFraction(y, barH, thumbH) {
    const span = barH - thumbH;
    if (span <= 0) return 0;
    return clamp((y - thumbH / 2) / span, 0, 1);
}
