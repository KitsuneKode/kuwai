// @ts-check

/** Kuu's form, "the waterline": one open bowl and a bead. Eight numbers are a pose:
 * width, left lip, right lip, depth, bead x, bead y, tilt and bead radius, on a 66 by 34 pill.
 * @typedef {number[]} Bowl */

/** @type {Record<string, Bowl>} */
export const POSES = {
    listen: [9, -6, -6, 7, 0, -1, 0, 2.5],
    think: [6.5, -7, -7, 7, 0, 0, -8, 2.25],
    speak: [12, 0, 0, 5, 0, -5, 0, 3],
    miss: [10, -3, 1, 6, 4, -4, 8, 2.35],
    ask: [8, -9, -9, 7, 0, -3, 0, 2.75],
    done: [10, -1, -1, 6, 0, 0, 0, 2.45],
    failed: [10, 1, 1, 4, 0, -2, 0, 2.35]
};
const SAME = { rest: "listen" };

/** The bead alone carries meaning in colour, and only for a decision, a checked success or a real failure.
 * @param {string} pose @param {boolean} [verified] @returns {"ink" | "orange" | "green" | "red"} */
export function tone(pose, verified) {
    return pose === "ask" ? "orange" : pose === "failed" ? "red" : pose === "done" && verified ? "green" : "ink";
}

const CATCH = [
    [0, 9, -6, -6, 7, 0, -1, 0, 2.5, 0],
    [25, 9, -6, -6, 7, 0, 0.5, 0, 2.5, 0],
    [48, 9.5, -4, -4, 7, 0, 3.5, 0, 2.55, 0],
    [72, 10, -3, -3, 9, 0, 4, 0, 2.8, 0],
    [98, 8, -5, -5, 8, 0, 0.5, -2, 2.5, 0],
    [120, 7, -7, -7, 7, 0, -2, -4, 2.3, 0],
    [145, 6, -8, -8, 7, 0, -2.4, -6, 2.25, 0],
    [174, 6.1, -8, -8, 7, 0, -1.5, -9, 2.25, 0],
    [205, 6.4, -7, -7, 7, 0, -0.5, -8.5, 2.25, 0],
    [240, 6.5, -7, -7, 7, 0, 0, -8, 2.25, 0]
];
const RING = [
    [0, 6.5, -7, -7, 7, 0, 0, -8, 2.25, 0],
    [95, 7, -7, -7, 7, 0, 1, -2, 2.4, 0],
    [210, 8, -6, -6, 6, 0, -5, 0, 2.4, 0],
    [340, 10, -2, -2, 5, 0, -10, 0, 2.4, 0],
    [500, 11, 0, 0, 5, 0, -2, 0, 2.5, 0],
    [550, 11, 1, 1, 7, 0, 3.45, 0, 2.5, 0.05],
    [610, 12, 0, 0, 8, 0, 1, 0, 2.45, 0.34],
    [725, 11, -2, -2, 7, 0, -2, 0, 2.45, 0.64],
    [865, 10, -1, -1, 6, 0, -0.4, 0, 2.45, 0.92],
    [1000, 10, -1, -1, 6, 0, 0, 0, 2.45, 0]
];
export const BLEND_MS = 100;
export const CONTACT_MS = 550;

/** @param {string} pose @returns {Bowl} */
export function shape(pose) {
    return POSES[/** @type {Record<string, string>} */ (SAME)[pose] || pose] || POSES.listen;
}

/** The way from where the bowl is now to a pose. `still` goes there at once.
 * @param {Bowl} from @param {string} was @param {string} pose @param {{ still?: boolean, ring?: boolean }} [how] */
export function plan(from, was, pose, how = {}) {
    const to = shape(pose);
    if (how.still) return { ms: 0, frames: [[0, ...to, 0]] };
    if (pose === "done" && how.ring) return { ms: RING[RING.length - 1][0], frames: [[0, ...from, 0], ...RING.slice(1)] };
    if (was === "listen" && pose === "think" && from.every((n, i) => Math.abs(n - POSES.listen[i]) < 0.01))
        return { ms: CATCH[CATCH.length - 1][0], frames: CATCH };
    return { ms: BLEND_MS, frames: [[0, ...from, 0], [BLEND_MS, ...to, 0]] };
}

/** The bowl and the ring `ms` into a plan: between two frames it eases, and at a turning point it rests.
 * @param {{ ms: number, frames: number[][] }} way @param {number} ms @returns {{ bowl: Bowl, ring: number }} */
export function at(way, ms) {
    const f = way.frames;
    const last = f[f.length - 1];
    if (!(ms < last[0])) return { bowl: last.slice(1, 9), ring: 0 };
    let i = 1;
    while (f[i][0] <= ms) i++;
    const a = f[i - 1], b = f[i];
    const span = b[0] - a[0], p = Math.max(0, (ms - a[0]) / span);
    const slope = (/** @type {number} */ k, /** @type {number} */ c) => {
        if (k < 1 || k >= f.length - 1) return 0;
        const d0 = (f[k][c] - f[k - 1][c]) / (f[k][0] - f[k - 1][0]);
        const d1 = (f[k + 1][c] - f[k][c]) / (f[k + 1][0] - f[k][0]);
        return d0 * d1 <= 0 ? 0 : 2 * d0 * d1 / (d0 + d1);
    };
    const bowl = [];
    for (let c = 1; c < 9; c++) {
        const m0 = slope(i - 1, c) * span, m1 = slope(i, c) * span;
        const p2 = p * p, p3 = p2 * p;
        bowl.push((2 * p3 - 3 * p2 + 1) * a[c] + (p3 - 2 * p2 + p) * m0 + (3 * p2 - 2 * p3) * b[c] + (p3 - p2) * m1);
    }
    return { bowl, ring: a[9] > 0 ? a[9] + (b[9] - a[9]) * p : 0 };
}

/** The bowl as an SVG path around (0, 0). @param {Bowl} b */
export function path(b) {
    const [w, left, right, depth] = b;
    return `M ${-w} ${left} C ${-w} ${depth - 3} ${-0.65 * w} ${depth} 0 ${depth} S ${w} ${depth - 3} ${w} ${right}`;
}
