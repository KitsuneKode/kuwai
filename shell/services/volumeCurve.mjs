// @ts-check

export const VOLUME_STEPS = Object.freeze([
    0, 0.02, 0.04, 0.07, 0.10, 0.14, 0.18, 0.23, 0.28, 0.34,
    0.40, 0.46, 0.53, 0.60, 0.68, 0.76, 0.84, 0.92, 1.00
]);

export const MAX_VOLUME = 1.0;

/** @param {unknown} v @returns {number} */
export function clampVolume(v) {
    const n = Number(v);
    if (!Number.isFinite(n) || n <= 0) return 0;
    return Math.min(MAX_VOLUME, Math.round(n * 100) / 100);
}

/** @param {unknown} v @param {number} [limit] @returns {number} */
export function applyLimit(v, limit) {
    const clean = clampVolume(v);
    if (typeof limit === "number" && Number.isFinite(limit) && limit > 0 && limit < MAX_VOLUME) {
        return Math.min(clean, Math.round(limit * 100) / 100);
    }
    return clean;
}

/**
 * @param {number} current
 * @param {number} direction
 * @param {{ limit?: number, fine?: boolean, muted?: boolean }} [opts]
 * @returns {{ volume: number, unmute: boolean }}
 */
export function stepVolume(current, direction, opts) {
    const o = opts || {};
    const cur = clampVolume(current);
    const cap = typeof o.limit === "number" && o.limit > 0 && o.limit < MAX_VOLUME
        ? Math.round(o.limit * 100) / 100 : MAX_VOLUME;
    const dir = direction > 0 ? 1 : direction < 0 ? -1 : 0;
    if (dir === 0) return { volume: Math.min(cur, cap), unmute: false };

    if (o.muted && dir > 0) {
        const start = cur > 0.005 ? Math.min(cur, cap) : Math.min(VOLUME_STEPS[1], cap);
        return { volume: start, unmute: true };
    }

    if (o.fine) {
        const delta = cur < 0.15 ? 0.01 : cur < 0.45 ? 0.02 : 0.03;
        const next = clampVolume(cur + dir * delta);
        return { volume: Math.min(next, cap), unmute: dir > 0 && next > 0 };
    }

    if (dir > 0) {
        for (let i = 0; i < VOLUME_STEPS.length; i++) {
            if (VOLUME_STEPS[i] > cur + 0.004) {
                return { volume: Math.min(VOLUME_STEPS[i], cap), unmute: true };
            }
        }
        return { volume: cap, unmute: true };
    }

    for (let i = VOLUME_STEPS.length - 1; i >= 0; i--) {
        if (VOLUME_STEPS[i] < cur - 0.004) {
            return { volume: Math.min(VOLUME_STEPS[i], cap), unmute: false };
        }
    }
    return { volume: 0, unmute: false };
}

/** @param {number} v @returns {number} */
export function volumeDb(v) {
    if (!(v > 0.0005)) return -Infinity;
    return 60 * Math.log10(v);
}
