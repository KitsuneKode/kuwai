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
 * an arriving opacity). Held in the hand on its way, it shows as it is.
 * @param {number} shapeW @param {number} shapeH @param {number} cw @param {number} ch @param {number} [held]
 */
export function fitIn(shapeW, shapeH, cw, ch, held = 0) {
    const fw = Math.min(1, shapeW / Math.max(1, cw));
    const fh = Math.min(1, shapeH / Math.max(1, ch));
    const t = clamp01((Math.min(fw, fh) - 0.8) / 0.2);
    return { w: fw, shown: Math.max(held, t * t * (3 - 2 * t)) };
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
 * The panel whose content has once fit the shape whole: the shown panel
 * as soon as its fit reaches 0.99, otherwise whichever panel had it before.
 * @param {number} shown @param {string} panel @param {string} settled
 */
export function settledPanel(shown, panel, settled) {
    return panel !== "" && shown >= 0.99 ? panel : settled;
}

/**
 * The fit an open panel's content is gated on. A panel that has already
 * fit whole keeps full opacity and scale while it grows (the shape clips
 * it); a panel that has not (opening, or another panel arriving) fades in
 * with fitIn.
 * @param {{ w: number, shown: number }} fit @param {string} panel @param {string} settled
 */
export function panelFit(fit, panel, settled) {
    return panel !== "" && panel === settled ? { w: 1, shown: 1 } : fit;
}
