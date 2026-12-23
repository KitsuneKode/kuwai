// @ts-check

export const NOTCH_WHEEL_UNIT = 120;
export const VOLUME_STEP = 0.05;
export const VOLUME_MAX = 1.5;

/**
 * Accumulates discrete mouse wheel angle deltas on the resting notch so
 * high-resolution wheels never jump.
 * @param {number} acc
 * @param {number} angleY
 * @param {boolean} natural
 * @returns {{ acc: number, steps: number }}
 */
export function wheelVolumeStep(acc, angleY, natural) {
    if (!angleY) return { acc, steps: 0 };
    const signed = (natural ? -1 : 1) * angleY;
    let next = acc + signed;
    let steps = 0;
    while (next >= NOTCH_WHEEL_UNIT) {
        next -= NOTCH_WHEEL_UNIT;
        steps += 1;
    }
    while (next <= -NOTCH_WHEEL_UNIT) {
        next += NOTCH_WHEEL_UNIT;
        steps -= 1;
    }
    return { acc: next, steps };
}

/**
 * Computes the next quantized volume level in [0, VOLUME_MAX].
 * @param {number} current
 * @param {number} steps
 * @returns {number}
 */
export function nextVolume(current, steps) {
    const raw = (Number(current) || 0) + steps * VOLUME_STEP;
    const clamped = Math.max(0, Math.min(VOLUME_MAX, raw));
    return Math.round(clamped * 20) / 20;
}
