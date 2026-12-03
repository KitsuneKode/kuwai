// @ts-check

/** @param {number} x */
function clamp01(x) {
    return Math.max(0, Math.min(1, x));
}

/**
 * Content of something that grows out of the island, from its spring v
 * (0..1). Arriving, it fades in over the middle of the growth. Leaving, it
 * fades over the first 60 % of the way home, so the resting row (restIn)
 * is already arriving when it goes: the notch is never empty in between.
 * @param {number} v
 * @param {boolean} arriving
 */
export function reveal(v, arriving) {
    return arriving ? clamp01((v - 0.25) / 0.5) : clamp01((v - 0.4) / 0.6);
}

/**
 * The resting row coming back as the strongest of the island's springs (v)
 * goes home: from 55 % of the way, full just before the shape lands.
 * @param {number} v
 */
export function restIn(v) {
    return clamp01((0.55 - v) / 0.5);
}

/**
 * How much of content w×h the shape holds right now: w (width share, for
 * its scale) and shown (0 below ~80 % either way, 1 when it all fits, for
 * an arriving opacity).
 * @param {number} shapeW @param {number} shapeH @param {number} cw @param {number} ch
 */
export function fitIn(shapeW, shapeH, cw, ch) {
    const fw = Math.min(1, shapeW / Math.max(1, cw));
    const fh = Math.min(1, shapeH / Math.max(1, ch));
    const t = clamp01((Math.min(fw, fh) - 0.8) / 0.2);
    return { w: fw, shown: t * t * (3 - 2 * t) };
}

/**
 * Leaving, content rides the shape home: scaled from its top edge to stay
 * inside it, so a shrinking shape never shears it and its fade (reveal)
 * never has to be cut short to hide the shear.
 * @param {number} shapeW @param {number} shapeH @param {number} cw @param {number} ch
 */
export function exitScale(shapeW, shapeH, cw, ch) {
    return Math.max(0, Math.min(1, shapeW / Math.max(1, cw), shapeH / Math.max(1, ch)));
}

/**
 * Whether the island's shape lets its window be its resting size (a strip
 * the screen's width, the resting notch's height). Width never needs more:
 * the strip is already as wide as any panel. Only a shape taller than the
 * resting notch, still on its way, does.
 * @param {boolean} settled @param {number} value @param {number} target @param {number} restH
 */
export function restWindowHolds(settled, value, target, restH) {
    return settled || Math.max(value, target) <= restH + 0.5;
}
