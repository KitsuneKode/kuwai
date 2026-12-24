// @ts-check

/** @typedef {"calm" | "natural" | "lively"} Feel */
/** @typedef {{ stiffness: number, damping: number, exitMs?: number }} Tier */

/** @type {readonly Feel[]} */
export const FEELS = Object.freeze(["calm", "natural", "lively"]);

const SLOWER = 0.7;
const LOOSER = 0.8;
const LEAST = 0.55;

/** @param {{ stiffness: number, damping: number }} tier @returns {number} */
export function ratio(tier) {
    return tier.damping / (2 * Math.sqrt(tier.stiffness));
}

/** @param {Tier} tier @param {number} stiffness @param {number} damping @returns {Tier} */
function like(tier, stiffness, damping) {
    return Object.assign({}, tier, { stiffness: stiffness, damping: damping });
}

/** @param {Tier} tier @param {unknown} feel @param {boolean} [leaving] @returns {Tier} */
export function tuned(tier, feel, leaving) {
    const own = ratio(tier);
    if (feel === "calm") {
        const stiffness = tier.stiffness * SLOWER;
        return like(tier, stiffness, 2 * Math.sqrt(stiffness) * Math.max(own, 1));
    }
    if (feel === "lively" && !leaving)
        return like(tier, tier.stiffness, tier.damping * Math.max(Math.min(own, LEAST), own * LOOSER) / own);
    return tier;
}
