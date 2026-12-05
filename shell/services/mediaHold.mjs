// @ts-check

export const mediaEvent = "kuwai-media";
export const graceMs = 250;
export const heldIdleS = 0.6;

/** @param {string} name @param {unknown} data @returns {boolean} */
export function isMediaKey(name, data) {
    return name === "custom" && String(data || "").trim() === mediaEvent;
}

/** @param {number} keyAt @param {number} now @returns {boolean} */
export function byMediaKey(keyAt, now) {
    return keyAt > 0 && now >= keyAt && now - keyAt <= graceMs;
}

/** @typedef {{ holding: boolean, grace: boolean }} Hold */

/** @returns {Hold} */
export function initial() {
    return { holding: false, grace: false };
}

/** @param {Hold} h @param {number} keyAt @param {number} now @returns {Hold} */
export function woke(h, keyAt, now) {
    if (byMediaKey(keyAt, now)) return { holding: true, grace: false };
    return { holding: false, grace: true };
}

/** @param {Hold} h @returns {Hold} */
export function touched(h) {
    return h.grace ? { holding: true, grace: false } : h;
}

/** @param {Hold} h @returns {Hold} */
export function graceOver(h) {
    return { holding: h.holding, grace: false };
}

/** @param {Hold} h @returns {boolean} */
export function up(h) {
    return h.holding || h.grace;
}
