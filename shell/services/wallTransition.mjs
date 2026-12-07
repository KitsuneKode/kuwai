// @ts-check

export const MODES = ["glass", "shards", "contour", "sweep", "fluted"];

/**
 * What a change plays: the mode asked for in Settings, else under auto a
 * theme's change plays the reeds (fluted) and a wallpaper's the light sweep,
 * or its subject when the picture's map is already made.
 * @param {string} want @param {string} kind @param {boolean} hasMap
 * @returns {string}
 */
export function pick(want, kind, hasMap) {
    if (MODES.indexOf(want) >= 0) return want;
    if (kind === "theme") return "fluted";
    return hasMap ? "subject" : "sweep";
}

/**
 * The sweep's direction in radians (screen y down), from the hour: it
 * travels with the sun, from the left in the morning, straight down from
 * the notch at noon, from the right in the evening.
 * @param {number} hour
 * @returns {number}
 */
export function sweepAngle(hour) {
    const day = Math.max(0, Math.min(1, (Number(hour) - 6) / 12));
    const low = 0.42;
    return low + (Math.PI - 2 * low) * day;
}

/**
 * How long a mode's reveal runs, from the Theme tokens it is given.
 * @param {string} mode @param {{ glass: number, cut: number, sweep: number, fluted: number }} ms
 * @returns {number}
 */
export function revealMs(mode, ms) {
    if (mode === "glass") return ms.glass;
    if (mode === "sweep") return ms.sweep;
    if (mode === "fluted") return ms.fluted;
    return ms.cut;
}

/**
 * Whether the shader eases the reveal itself (a linear t) or the caller does.
 * @param {string} mode
 * @returns {boolean}
 */
export function shaderEased(mode) {
    return mode === "glass" || mode === "sweep" || mode === "fluted";
}
