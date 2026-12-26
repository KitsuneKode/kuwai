// @ts-check

/** @typedef {[number, number]} P */
/** @typedef {[number, number, number, number]} Q */
/** @typedef {{ hx: number, hy: number, size: number, tilt: number, turn: number, blink: number, wide: number, earL: number, earR: number, rx: number, ry: number, long: number, a0: number, a1: number, a2: number, a3: number, a4: number, a5: number, lit: number, sink: number, hip: number, fan: number, o1: number, o2: number, o3: number, o4: number, mouth: number, signShow: number, level: number, flip?: number, sway?: number }} Figure */
/** @typedef {{ role: string, points: P[], wide?: number }} Part */
/** @typedef {{ tone: string, eyeMode: string, sign: string, accent2?: string }} Mood */

export const KEYS = /** @type {(Exclude<keyof Figure, "flip" | "sway">)[]} */ ([
    "hx", "hy", "size", "tilt", "turn", "blink", "wide", "earL", "earR",
    "rx", "ry", "long", "a0", "a1", "a2", "a3", "a4", "a5",
    "lit", "sink", "hip", "fan", "o1", "o2", "o3", "o4",
    "mouth", "signShow", "level"
]);
export const TALL = 52;
export const SPAN = 88;
export const SWING = 13;
export const RIM = 0.5;
export const PARTS = 25;
export const FAN_PARTS = 32;

/** @type {Figure} */
const REST = {
    hx: -7.8, hy: 0, size: 1, tilt: 0, turn: 0, blink: 0, wide: 0, earL: 0, earR: 0,
    rx: 8.6, ry: 0.4, long: 49.5, a0: 34, a1: 54, a2: 98, a3: 134, a4: 122, a5: 24,
    lit: 1, sink: 0, hip: 0, fan: 0, o1: 0, o2: 0, o3: 0, o4: 0,
    mouth: 0, signShow: 0, level: 0.7
};

/** @param {Partial<Figure>} o @returns {Figure} */
function pose(o) { return Object.assign({}, REST, o); }

export const REACTION_POSES = /** @type {const} */ ([
    "agent_waiting",
    "agent_done",
    "agent_milestone",
    "agent_failed",
    "all_quiet",
    "volume_up",
    "volume_down",
    "volume_muted",
    "battery_low",
    "battery_plugged",
    "long_idle",
    "late_night"
]);

/** @type {Record<string, Figure>} */
export const POSES = {
    rest: REST,
    agent_waiting: pose({ wide: 1, hy: 1.4, tilt: 3, hx: -9.8, earL: -7, earR: -7, long: 47, rx: 7, ry: 1, a0: 40, a1: 76, a2: 38, a3: -24, a4: -80, a5: -56, signShow: 1 }),
    agent_done: pose({ blink: 1, hx: -6, hy: 0.6, earL: 6, earR: 6, rx: 11, ry: 1, long: 74, a0: 22, a1: 68, a2: 122, a3: 176, a4: 198, a5: 118, hip: 1, signShow: 1 }),
    agent_milestone: pose({ hx: 0, hy: 0, size: 0.76, rx: 0, ry: 18, long: 32.4, a0: 90, a1: 90, a2: 90, a3: 90, a4: 92, a5: 118, fan: 1, o1: 1, o2: 1, o3: 1, o4: 1, signShow: 1 }),
    agent_failed: pose({ hx: -5.4, hy: 2.2, tilt: 9, turn: 0.25, earL: 28, earR: 28, rx: 10.5, ry: 1, long: 44, a0: 12, a1: 42, a2: 8, a3: 48, a4: 10, a5: 38, lit: 0.92, signShow: 1 }),
    all_quiet: pose({ blink: 1, hx: -7.2, hy: 2.2, tilt: -3, earL: 12, earR: 12, rx: 10.2, ry: 1.0, long: 56, a0: 42, a1: 72, a2: 112, a3: 140, a4: 118, a5: 60, lit: 0.48, hip: 0.5, signShow: 1 }),
    volume_up: pose({ wide: 0.85, hx: -8.6, hy: 1.0, tilt: -5, turn: -0.42, earL: -10, earR: -6, rx: 8.6, ry: 0.8, long: 50, a0: 28, a1: 58, a2: 26, a3: -34, a4: -76, a5: -44, mouth: 1, lit: 1, signShow: 1, level: 0.85 }),
    volume_down: pose({ hx: -6.2, hy: -0.4, tilt: 5, turn: -0.3, earL: 16, earR: 12, rx: 9.2, ry: 0.4, long: 46, a0: 52, a1: 76, a2: 104, a3: 124, a4: 98, a5: 42, lit: 0.62, signShow: 1, level: 0.35 }),
    volume_muted: pose({ blink: 1, hx: -6.2, hy: 0.8, tilt: 2, earL: 34, earR: 34, rx: 10.4, ry: 1, long: 66, a0: 36, a1: 82, a2: 136, a3: 184, a4: 196, a5: 138, lit: 0, hip: 0.8, signShow: 1 }),
    battery_low: pose({ blink: 0.54, hx: -7.4, hy: 4.2, tilt: -11, earL: 24, earR: 20, rx: 9.8, ry: 1.4, long: 42, a0: 76, a1: 88, a2: 96, a3: 98, a4: 94, a5: 84, lit: 0.38, signShow: 1 }),
    battery_plugged: pose({ wide: 1, hx: -8.8, hy: -0.6, tilt: -4, earL: -12, earR: -12, rx: 7.4, ry: 0.6, long: 51, a0: 24, a1: 54, a2: 12, a3: -44, a4: -88, a5: -52, lit: 1, signShow: 1 }),
    long_idle: pose({ blink: 1, hx: -4.2, hy: 3.4, size: 0.94, tilt: 7, earL: 16, earR: 16, rx: 11.4, ry: 1.6, long: 74, a0: 26, a1: 72, a2: 128, a3: 184, a4: 208, a5: 136, lit: 0.48, hip: 1, signShow: 1 }),
    late_night: pose({ blink: 0.36, hx: -7.4, hy: 1.8, tilt: -7, turn: 0.25, earL: 10, earR: 14, rx: 10.8, ry: 1.2, long: 68, a0: 30, a1: 74, a2: 126, a3: 170, a4: 176, a5: 106, lit: 0.86, hip: 0.72, signShow: 1 }),
    coil: pose({ blink: 1, hx: 0, hy: -1, size: 0.84, earL: 10, earR: 10, rx: 0, ry: 10, long: 32, a0: 90, a1: 90, a2: 90, a3: 90, a4: 96, a5: 130, fan: 1 }),
    crouch: pose({ blink: 1, hx: 0, hy: -4, size: 0.7, earL: 16, earR: 16, rx: 0, ry: 8, long: 21, a0: 90, a1: 90, a2: 90, a3: 90, a4: 90, a5: 104, fan: 1 }),
    gone: pose({ long: 46, hy: -36, tilt: 5, rx: 6, ry: -62, sink: -40, lit: 0, signShow: 0, mouth: 0, a0: 90, a1: 90, a2: 90, a3: 90, a4: 90, a5: 90 })
};

/** @type {Record<string, Mood>} */
export const MOODS = {
    rest: { tone: "pale", eyeMode: "open", sign: "" },
    coil: { tone: "pale", eyeMode: "sleep", sign: "" },
    crouch: { tone: "pale", eyeMode: "sleep", sign: "" },
    gone: { tone: "pale", eyeMode: "open", sign: "" },
    agent_waiting: { tone: "needs", eyeMode: "open", sign: "bang" },
    agent_done: { tone: "done", eyeMode: "happy", sign: "check" },
    agent_milestone: { tone: "pale", eyeMode: "open", sign: "crest", accent2: "star" },
    agent_failed: { tone: "failed", eyeMode: "wince", sign: "cross" },
    all_quiet: { tone: "quiet", eyeMode: "sleep", sign: "exhale" },
    volume_up: { tone: "sound", eyeMode: "open", sign: "wave3" },
    volume_down: { tone: "sound", eyeMode: "open", sign: "wave1" },
    volume_muted: { tone: "muted", eyeMode: "squint", sign: "mute" },
    battery_low: { tone: "needs", eyeMode: "heavy", sign: "lowbat", accent2: "failed" },
    battery_plugged: { tone: "done", eyeMode: "open", sign: "bolt" },
    long_idle: { tone: "pale", eyeMode: "sleep", sign: "zzz" },
    late_night: { tone: "night", eyeMode: "night", sign: "moon", accent2: "star" }
};

/** @param {number} v @param {number} lo @param {number} hi */
export function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)); }

const RAD = Math.PI / 180, K = 0.053, TURN = 26;

/** @param {P} p @param {number} deg @param {P} [about] @returns {P} */
function spin(p, deg, about = [0, 0]) {
    const c = Math.cos(deg * RAD), s = Math.sin(deg * RAD), x = p[0] - about[0], y = p[1] - about[1];
    return [about[0] + x * c - y * s, about[1] + x * s + y * c];
}

/** @type {Q[]} */
const HALF = [
    [0, 122, 0, 0], [22, 122, 0, 0], [40, 125, 0, 0], [58, 131, -10, 0],
    [84, 92, -20, 1], [130, 36, -20, 1], [196, 12, -20, 1],
    [206, 9, -20, 1], [214, 12, -20, 1], [219, 22, -20, 1],
    [240, 74, -25, 1], [250, 170, -25, 0.8], [215, 247, -10, 0],
    [226, 276, 0, 0], [246, 302, 0, 0], [269, 324, -10, 0],
    [258, 334, 0, 0], [248, 341, 0, 0], [235, 347, 0, 0],
    [242, 354, 0, 0], [250, 359, 0, 0], [259, 363, 0, 0],
    [224, 402, 30, 0], [172, 421, 60, 0], [124, 437, 90, 0],
    [92, 449, 120, 0], [78, 520, 150, 0], [0, 523, 170, 0]
];
/** @type {P[]} */
const HAUNCH = [[15.6, 9.4], [12, 9.6], [9.8, 12.6], [9.6, 16], [9.4, 18.6], [10.6, 20.4], [12.8, 21]];
/** @type {Q[]} */
const INNER = [
    [193, 50, -20, 1], [162, 78, -20, 1], [128, 122, -15, 1], [111, 163, -10, 0.6],
    [142, 176, -10, 0.5], [170, 196, -10, 0.4], [187, 223, -10, 0.3],
    [208, 176, -20, 0.7], [212, 110, -20, 1], [193, 50, -20, 1]
];
/** @type {Q[]} */
const EYE = [
    [161, 299, 40, 0], [140, 299, 50, 0], [128, 300, 60, 0], [116, 303, 65, 0],
    [92, 314, 80, 0], [66, 344, 90, 0], [52, 377, 95, 0],
    [84, 378, 85, 0], [108, 376, 75, 0], [126, 366, 65, 0],
    [146, 354, 55, 0], [158, 328, 45, 0], [161, 299, 40, 0]
];
/** @type {Q[]} */
const NOSE = [
    [0, 457, 190, 0], [20, 457, 185, 0], [31, 461, 180, 0], [29, 471, 180, 0],
    [25, 485, 180, 0], [12, 494, 185, 0], [0, 494, 190, 0]
];
const EAR = /** @type {P} */ ([140, 215]);

/** @param {P[]} c @param {number} n @returns {P[]} */
function curve(c, n) {
    /** @type {P[]} */
    const out = [c[0]];
    for (let i = 0; i + 3 < c.length; i += 3) {
        const [a, b, d, e] = [c[i], c[i + 1], c[i + 2], c[i + 3]];
        for (let j = 1; j <= n; j++) {
            const t = j / n, u = 1 - t, w = [u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t];
            out.push([a[0] * w[0] + b[0] * w[1] + d[0] * w[2] + e[0] * w[3], a[1] * w[0] + b[1] * w[1] + d[1] * w[2] + e[1] * w[3]]);
        }
    }
    return out;
}

const GIRTH = [2.8, 3.2, 3.7, 4.5, 5.4, 6.4, 7.3, 7.2, 5.9, 3.3, 0];
const SLIM = [1.5, 1.8, 2.2, 2.8, 3.5, 4.1, 4.7, 4.7, 4, 2.4, 0];

/** @param {number[]} list @param {number} at */
function glide(list, at) {
    const last = list.length - 1, f = clamp(at, 0, 1) * last, i = Math.min(last - 1, Math.floor(f)), t = f - i, u = 1 - t;
    const k = (/** @type {number} */ j) => j < 0 ? 2 * list[0] - list[1] : j > last ? 2 * list[last] - list[last - 1] : list[j];
    return (u * u * u * k(i - 1) + (3 * t * t * t - 6 * t * t + 4) * k(i) + (3 * u * u * u - 6 * u * u + 4) * k(i + 1) + t * t * t * k(i + 2)) / 6;
}

/** @typedef {{ at: P[], way: number[], girth: number[] }} Spine */
const STEPS = 48;

/** @param {P} root @param {number} long @param {number[]} turns @param {number[]} girth @returns {Spine} */
function spine(root, long, turns, girth) {
    /** @type {P[]} */
    const at = [root];
    const way = [glide(turns, 0)];
    for (let i = 1; i <= STEPS; i++) {
        const a = glide(turns, (i - 0.5) / STEPS), p = at[i - 1];
        at.push([p[0] + Math.cos(a * RAD) * long / STEPS, p[1] + Math.sin(a * RAD) * long / STEPS]);
        way.push(glide(turns, i / STEPS));
    }
    return { at, way, girth };
}

/** @param {Spine} b @param {number} s @param {number} v @returns {P} */
function on(b, s, v) {
    const f = clamp(s, 0, 1) * STEPS, i = Math.min(STEPS - 1, Math.floor(f)), t = f - i;
    const a = (b.way[i] + (b.way[i + 1] - b.way[i]) * t) * RAD, r = v * Math.max(0, glide(b.girth, s));
    return [b.at[i][0] + (b.at[i + 1][0] - b.at[i][0]) * t - Math.sin(a) * r, b.at[i][1] + (b.at[i + 1][1] - b.at[i][1]) * t + Math.cos(a) * r];
}

/** @type {P[]} */
const FLAME = [
    [0.99, 0], [0.94, 0.7], [0.86, 0.82], [0.78, 0.84], [0.73, 0.87], [0.67, 0.88], [0.63, 0.78],
    [0.66, 0.72], [0.69, 0.62], [0.706, 0.5], [0.67, 0.34], [0.61, 0.16], [0.545, 0.12],
    [0.59, 0], [0.64, -0.12], [0.682, -0.24], [0.66, -0.36], [0.635, -0.5], [0.6, -0.58],
    [0.66, -0.72], [0.76, -0.82], [0.84, -0.78], [0.91, -0.76], [0.955, -0.6], [0.99, 0]
];
/** @type {P[]} */
const CORE = [
    [0.93, -0.02], [0.89, 0.36], [0.85, 0.44], [0.82, 0.46], [0.795, 0.46], [0.775, 0.44], [0.75, 0.4],
    [0.77, 0.34], [0.785, 0.28], [0.795, 0.2], [0.765, 0.12], [0.73, 0.02], [0.685, -0.04],
    [0.71, -0.1], [0.755, -0.14], [0.785, -0.2], [0.775, -0.28], [0.765, -0.34], [0.745, -0.4],
    [0.8, -0.44], [0.85, -0.42], [0.88, -0.36], [0.905, -0.28], [0.92, -0.16], [0.93, -0.02]
];

/** @param {Spine} b @param {number} n @returns {P[]} */
function hide(b, n) {
    const m = n * 5, list = Array.from({ length: m + 1 }, (_, i) => i / m);
    return list.map(s => on(b, s, 1)).concat(list.reverse().map(s => on(b, s, -1)));
}

/** @param {Spine} b @param {P[]} shape @param {number} lit @param {number} n @param {number} big @returns {P[]} */
function blaze(b, shape, lit, n, big) {
    if (lit < 0.03) return [];
    return curve(shape, n).map(([s, v]) => on(b, 0.99 - (0.99 - s) * lit * big, v * (0.4 + 0.6 * lit)));
}

/** @type {P[][]} */
const BACKS = [
    [[-8, -40], [-8, -20], [-10.4, -1], [-10.2, 0], [-10.6, 1.4], [-11.2, 2.4], [-12, 3.5], [-11, 9], [-5, 14], [5.4, 15], [8.6, 14.6], [10.4, 12.2], [10.8, 8.9], [10.8, 6.6], [10.2, 3], [9.6, 0], [9, -10], [9, -20], [9, -40]],
    [[-8, -40], [-8, -20], [-9, -1], [-9, 0], [-10, 3], [-11, 6], [-11, 10], [-9, 22], [-4, 31], [6, 33], [15, 33], [22, 28], [22.6, 17], [23, 9], [18, 2], [13, 0], [12, -10], [12, -20], [12, -40]],
    [[-8, -40], [-8, -20], [-8, -1], [-8, 0], [-8, 4], [-8, 8], [-8, 12], [-6, 18], [-3, 20], [0, 20], [3, 20], [6, 18], [8, 12], [8, 8], [8, 4], [8, 0], [8, -10], [8, -20], [8, -40]]
];

/** @param {P[]} way @param {number} r @returns {P[]} */
function ribbon(way, r) {
    if (way.length < 2) return [];
    const last = way.length - 1;
    /** @param {number} side */
    const edge = side => way.map((p, i) => {
        const a = way[Math.max(0, i - 1)], b = way[Math.min(last, i + 1)];
        const dx = b[0] - a[0], dy = b[1] - a[1], d = Math.hypot(dx, dy) || 1;
        return /** @type {P} */ ([p[0] - dy / d * r * side, p[1] + dx / d * r * side]);
    });
    return edge(1).concat(edge(-1).reverse());
}

/** @param {number} cx @param {number} cy @param {number} rx @param {number} ry @param {number} [segs] @returns {P[]} */
function oval(cx, cy, rx, ry, segs = 12) {
    return Array.from({ length: segs }, (_, i) => {
        const a = i * Math.PI * 2 / segs;
        return /** @type {P} */ ([cx + Math.cos(a) * rx, cy + Math.sin(a) * ry]);
    });
}

/** @param {number} cx @param {number} cy @param {number} r @param {number} startDeg @param {number} endDeg @param {number} halfW @param {number} [segs] @returns {P[]} */
function arcStroke(cx, cy, r, startDeg, endDeg, halfW, segs = 10) {
    /** @type {P[]} */
    const pts = [];
    for (let i = 0; i <= segs; i++) {
        const a = (startDeg + (endDeg - startDeg) * i / segs) * RAD;
        pts.push([cx + Math.cos(a) * r, cy + Math.sin(a) * r]);
    }
    return ribbon(pts, halfW);
}

/** @param {number} cx @param {number} cy @param {number} rOut @param {number} rIn @returns {P[]} */
function star4(cx, cy, rOut, rIn) {
    /** @type {P[]} */
    const pts = [];
    for (let i = 0; i < 8; i++) {
        const a = i * Math.PI / 4, r = i % 2 === 0 ? rOut : rIn;
        pts.push([cx + Math.cos(a) * r, cy + Math.sin(a) * r]);
    }
    return pts;
}

/** @param {number} x @param {number} y @param {number} w @param {number} h @returns {P[]} */
function box(x, y, w, h) {
    return [[x, y], [x + w, y], [x + w, y + h], [x, y + h]];
}

/**
 * @param {P[]} pts
 * @param {number} ax
 * @param {number} ay
 * @param {number} scale
 * @param {number} flip
 * @param {boolean} mirrorShape
 * @returns {P[]}
 */
function placeSign(pts, ax, ay, scale, flip, mirrorShape) {
    const dir = flip === -1 ? -1 : 1;
    const cx = ax * dir;
    return pts.map(p => /** @type {P} */ ([cx + (p[0] - ax) * scale * (mirrorShape ? dir : 1), ay + (p[1] - ay) * scale]));
}

/** @param {Figure} f @param {Mood} mood @returns {Part[]} */
function signParts(f, mood) {
    const empty = /** @type {Part} */ ({ role: "none", points: [] });
    const k = clamp(f.signShow || 0, 0, 1);
    const kind = mood.sign || "";
    if (!kind || k < 0.05) return [empty, empty, empty, empty, empty];
    const flip = f.flip === -1 ? -1 : 1;
    const sc = 0.55 + 0.45 * k;
    const primary = "tone";
    const secondary = mood.accent2 || primary;
    /** @type {Part[]} */
    const list = [];
    /** @param {string} role @param {P[]} pts @param {number} ax @param {number} ay @param {boolean} [mirror] */
    const add = (role, pts, ax, ay, mirror = false) => list.push({ role, points: placeSign(pts, ax, ay, sc, flip, mirror) });

    if (kind === "bang") {
        const ax = -31.5, ay = 13;
        add(primary, [[ax - 1.5, ay - 7.5], [ax + 1.5, ay - 7.5], [ax + 0.9, ay + 2.2], [ax - 0.9, ay + 2.2]], ax, ay, false);
        add(primary, oval(ax, ay + 5.6, 1.5, 1.5, 10), ax, ay, false);
    } else if (kind === "check") {
        const ax = -31, ay = 14;
        add(primary, ribbon([[ax - 5.2, ay + 0.4], [ax - 1.4, ay + 4.4], [ax + 5.8, ay - 4.4]], 1.45), ax, ay, false);
    } else if (kind === "crest") {
        add(secondary, star4(-15.5, 4.4, 3.0, 0.95), -15.5, 4.4, true);
        add(secondary, star4(15.5, 4.4, 3.0, 0.95), 15.5, 4.4, true);
    } else if (kind === "cross") {
        const ax = -30.5, ay = 14;
        add(primary, ribbon([[ax - 4.8, ay - 4.8], [ax + 4.8, ay + 4.8]], 1.5), ax, ay, false);
        add(primary, ribbon([[ax + 4.8, ay - 4.8], [ax - 4.8, ay + 4.8]], 1.5), ax, ay, false);
    } else if (kind === "exhale") {
        const ax = -30, ay = 22.5;
        const w1 = curve([[ax + 5.6, ay - 1.4], [ax + 1.8, ay - 4.2], [ax - 2.6, ay - 0.6], [ax - 6.6, ay - 3.6]], 10);
        const w2 = curve([[ax + 4.6, ay + 3.2], [ax + 0.6, ay + 0.8], [ax - 3.6, ay + 4.6], [ax - 7.4, ay + 2.0]], 10);
        add(primary, ribbon(w1, 1.0), ax, ay, true);
        add(primary, ribbon(w2, 0.9), ax, ay, true);
    } else if (kind === "wave3") {
        const ax = -22, ay = 22.5;
        const lv = clamp(f.level ?? 0.85, 0, 1);
        const arcs = lv >= 0.62 ? 3 : lv >= 0.28 ? 2 : 1;
        add(primary, arcStroke(ax + 3.0, ay, 5.0, 144, 216, 1.05, 10), ax, ay, true);
        if (arcs >= 2) add(primary, arcStroke(ax + 3.0, ay, 8.8, 140, 220, 1.05, 11), ax, ay, true);
        if (arcs >= 3) add(primary, arcStroke(ax + 3.0, ay, 12.6, 138, 222, 1.05, 12), ax, ay, true);
    } else if (kind === "wave1") {
        const ax = -25, ay = 22;
        add(primary, arcStroke(ax + 4.0, ay, 5.2, 148, 212, 1.0, 10), ax, ay, true);
        add(primary, box(ax - 10.2, ay - 0.95, 5.8, 1.9), ax, ay, false);
    } else if (kind === "mute") {
        const ax = -32.5, ay = 14;
        add(primary, arcStroke(ax, ay, 4.9, 0, 360, 1.05, 18), ax, ay, false);
        add(primary, ribbon([[ax - 3.6, ay - 3.6], [ax + 3.6, ay + 3.6]], 1.1), ax, ay, false);
    } else if (kind === "lowbat") {
        const ax = -33.5, ay = 13;
        add(primary, box(ax - 6.6, ay - 3.8, 12.4, 7.6), ax, ay, false);
        add("base", box(ax - 5.3, ay - 2.5, 9.8, 5.0), ax, ay, false);
        add(primary, box(ax + 6.2, ay - 1.7, 1.6, 3.4), ax, ay, false);
        add(secondary, box(ax - 4.3, ay - 1.6, 2.7, 3.2), ax, ay, false);
    } else if (kind === "bolt") {
        const ax = -31, ay = 14;
        add(primary, [
            [ax + 1.8, ay - 7.8], [ax - 4.4, ay + 0.6], [ax - 0.4, ay + 0.6],
            [ax - 2.2, ay + 7.8], [ax + 4.6, ay - 0.8], [ax + 0.4, ay - 0.8]
        ], ax, ay, false);
    } else if (kind === "zzz") {
        const ax = -30, ay = 12.5;
        add(primary, ribbon([[ax - 7.8, ay - 5.0], [ax - 1.6, ay - 5.0], [ax - 7.8, ay + 1.4], [ax - 1.4, ay + 1.4]], 0.95), ax, ay, false);
        add(primary, ribbon([[ax + 1.2, ay + 1.8], [ax + 5.6, ay + 1.8], [ax + 1.2, ay + 6.2], [ax + 5.8, ay + 6.2]], 0.8), ax, ay, false);
    } else if (kind === "moon") {
        const ax = -32, ay = 14;
        /** @type {P[]} */
        const crescent = [];
        for (let i = 0; i <= 14; i++) {
            const a = (38 + 244 * i / 14) * RAD;
            crescent.push([ax + Math.cos(a) * 5.8, ay + Math.sin(a) * 5.8]);
        }
        for (let i = 14; i >= 0; i--) {
            const a = (58 + 204 * i / 14) * RAD;
            crescent.push([ax + 2.5 + Math.cos(a) * 4.4, ay - 0.5 + Math.sin(a) * 4.4]);
        }
        add(primary, crescent, ax, ay, false);
        add(secondary, star4(ax + 4.2, ay - 1.4, 2.4, 0.78), ax, ay, false);
    }
    while (list.length < 5) list.push(empty);
    return list.slice(0, 5);
}

/** @param {P[]} way @param {number} wide @param {number} n @returns {P[]} */
function crease(way, wide, n) {
    const line = curve(way.length % 3 === 1 ? way : smooth(way), n), last = line.length - 1;
    const side = (/** @type {number} */ m) => line.map((p, i) => {
        const a = line[Math.max(0, i - 1)], b = line[Math.min(last, i + 1)], d = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1, r = m * wide / 2 * Math.sin(Math.PI * i / last);
        return /** @type {P} */ ([p[0] - (b[1] - a[1]) / d * r, p[1] + (b[0] - a[0]) / d * r]);
    });
    return side(1).concat(side(-1).reverse());
}

/** @param {P[]} p @returns {P[]} */
function smooth(p) {
    /** @type {P[]} */
    const out = [p[0]];
    for (let i = 0; i < p.length - 1; i++) {
        const a = p[Math.max(0, i - 1)], b = p[i], c = p[i + 1], d = p[Math.min(p.length - 1, i + 2)];
        out.push([b[0] + (c[0] - a[0]) / 6, b[1] + (c[1] - a[1]) / 6], [c[0] - (d[0] - b[0]) / 6, c[1] - (d[1] - b[1]) / 6], c);
    }
    return out;
}

/** @param {number} m @param {boolean} happy @param {number} n @returns {Q[]} */
function arc(m, happy, n) {
    const h = happy ? -1 : 1, list = Array.from({ length: n * 2 + 1 }, (_, i) => i / (n * 2));
    const row = (/** @type {number} */ thick) => list.map(t => {
        const u = 2 * t - 1;
        return /** @type {Q} */ ([108 + 52 * u, 350 + h * (thick * (1 - u * u) - 14) - (happy ? 6 * u : 0), 70 - 20 * u, 0]);
    });
    return row(44).concat(row(22).reverse());
}

/** @param {number} _m @returns {Q[]} */
function winceEye(_m) {
    const pts = ribbon([[156, 316], [62, 348], [156, 378]], 16);
    return pts.map(p => /** @type {Q} */ ([p[0], p[1], 75, 0]));
}

/** @param {number} _m @returns {Q[]} */
function squintEye(_m) {
    const pts = ribbon([[58, 352], [158, 352]], 15);
    return pts.map(p => /** @type {Q} */ ([p[0], p[1], 75, 0]));
}

/**
 * @param {Figure} f
 * @param {Mood} mood
 * @param {number} [n]
 * @returns {Part[]}
 */
export function parts(f, mood, n = 8) {
    const lit = clamp(f.lit, 0, 1), hip = clamp(f.hip, 0, 1), open = clamp(f.fan, 0, 1);
    const ply = 0.5 * clamp(2.5 * hip - 1.5, 0, 1) * clamp(1 + f.sink / 6, 0, 1);
    const tail = spine([f.rx, f.ry], f.long, [f.a0, f.a1, f.a2, f.a3, f.a4, f.a5], f.fan > 0 ? GIRTH.map((g, i) => g + (SLIM[i] - g) * open) : GIRTH);
    const back = curve(BACKS[0].map((p, i) => /** @type {P} */ ([0, 1].map(k => {
        const v = p[k] + (BACKS[1][i][k] - p[k]) * hip;
        return v + (BACKS[2][i][k] - v) * open + k * f.sink;
    }))).map(p => spin(p, f.sway || 0)), n);
    const stem = Math.min(-20, f.ry - 1), fur = /** @type {P[]} */ ([[f.rx - GIRTH[0], stem]]).concat(hide(tail, n), [[f.rx + GIRTH[0], stem]]);
    const s = Math.sin(f.turn * TURN * RAD), c = Math.cos(f.turn * TURN * RAD);
    /** @param {Q} q @param {number} m @param {number} ear @returns {P} */
    const set = (q, m, ear) => {
        const p = q[3] ? spin([q[0], q[1]], ear * q[3], EAR) : /** @type {P} */ ([q[0], q[1]]);
        const x = (p[0] * m * c + q[2] * s) * K, y = p[1] * K;
        const r = spin([x, y - 15], f.tilt);
        return [f.hx + r[0] * f.size, f.hy + (r[1] + 15) * f.size + (f.size < 1 ? (1 - f.size) * 1.4 : 0)];
    };
    const right = HALF.map(q => set(q, 1, f.earR)), left = HALF.map(q => set(q, -1, f.earL));
    const skull = curve(right, n).concat(curve(left, n).reverse());
    const flameScale = (1 - 0.16 * open) * Math.min(1, 50 / f.long);
    /** @type {Part[]} */
    const out = [
        { role: "line", points: back, wide: RIM }, { role: "line", points: fur, wide: RIM },
        { role: "base", points: back }, { role: "base", points: fur },
        { role: "line", points: ply > 0 ? crease(HAUNCH.map(p => spin(p, f.sway || 0)), ply, n) : [] },
        { role: "line", points: ply > 0 ? crease([0.2, 0.32, 0.44, 0.56, 0.68, 0.76].map(at => on(tail, at, 0.94)), ply, n) : [] },
        { role: "tone", points: blaze(tail, FLAME, lit, n, flameScale) },
        { role: mood.tone === "pale" || mood.tone === "muted" ? "none" : "heart", points: blaze(tail, CORE, lit, n, flameScale) },
        { role: "line", points: skull, wide: RIM }, { role: "base", points: skull }
    ];
    for (const m of [1, -1]) out.push({ role: "ear", points: curve(INNER.map(q => set(q, m, m > 0 ? f.earR : f.earL)), n) });
    out.push({ role: "nose", points: curve(NOSE.map(q => set(q, 1, 0)), n).concat(curve(NOSE.map(q => set(q, -1, 0)), n).reverse()) });
    const mouthOpen = clamp(f.mouth || 0, 0, 1);
    const mouthPts = mouthOpen > 0.08 ? [
        set([-30 * mouthOpen, 499, 178, 0], 1, 0),
        set([0, 496, 182, 0], 1, 0),
        set([30 * mouthOpen, 499, 178, 0], 1, 0),
        set([20 * mouthOpen, 514, 174, 0], 1, 0),
        set([0, 518, 175, 0], 1, 0),
        set([-20 * mouthOpen, 514, 174, 0], 1, 0)
    ] : [];
    out.push({ role: mouthPts.length ? "tone" : "none", points: mouthPts });

    const mode = mood.eyeMode || "open";
    const shut = f.blink > 0.82 || mode === "happy" || mode === "sleep" || mode === "wince" || mode === "squint";
    for (const m of [1, -1]) {
        if (mode === "wince") {
            out.push({ role: "eye", points: winceEye(m).map(q => set(q, m, 0)) }, { role: "slit", points: [] }, { role: "glint", points: [] });
            continue;
        }
        if (mode === "squint") {
            out.push({ role: "eye", points: squintEye(m).map(q => set(q, m, 0)) }, { role: "slit", points: [] }, { role: "glint", points: [] });
            continue;
        }
        if (shut) {
            out.push({ role: "eye", points: arc(m, mode === "happy", n).map(q => set(q, m, 0)) }, { role: "slit", points: [] }, { role: "glint", points: [] });
            continue;
        }
        const lidDrop = mode === "heavy" ? Math.max(f.blink, 0.52) : mode === "night" ? Math.max(f.blink, 0.34) : f.blink;
        const lid = (/** @type {Q} */ q) => /** @type {Q} */ ([q[0], 372 + (q[1] - 372) * (1 - lidDrop) * (1 + 0.16 * f.wide), q[2], 0]);
        out.push({ role: "eye", points: curve(EYE.map(q => set(lid(q), m, 0)), n) });
        const slit = Array.from({ length: 24 }, (_, i) => {
            const a = i * Math.PI / 12, y = 339 + 31 * Math.sin(a);
            return set(lid([103 + 15.5 * Math.cos(a) - 0.1 * (y - 339) + m * f.turn * 15, y, 80, 0]), m, 0);
        });
        const glint = Array.from({ length: 12 }, (_, i) => set(lid([104 + 10 * Math.cos(i * Math.PI / 6) + m * f.turn * 15, 326 + 10 * Math.sin(i * Math.PI / 6), 80, 0]), m, 0));
        out.push({ role: "slit", points: slit }, { role: "glint", points: glint });
    }
    const baseParts = flipped(out, f);
    const signs = signParts(f, mood);
    return baseParts.concat(signs);
}

const TONES = ["pale", "needs", "done", "needs", "pale"];

/** @param {Figure} f @param {number} [n] @returns {Part[]} */
export function fan(f, n = 8) {
    /** @type {Part[]} */
    const out = [], open = [0, f.o1, f.o2, f.o3, f.o4];
    for (let i = 4; i > 0; i--) for (const m of [1, -1]) {
        const o = open[i];
        if (o < 0.02) { for (let k = 0; k < 4; k++) out.push({ role: "none", points: [] }); continue; }
        const turn = 28.5 * i * o * m, way = m * Math.min(1, o), lit = clamp(1.4 * o - 0.2, 0, 1);
        const b = spine([f.rx, f.ry], f.long, [f.a0 - turn * 0.86, f.a1 - turn * 0.92, f.a2 - turn - way * 5, f.a3 - turn - way * 6, f.a4 - turn + way * 6 - 2 * o, f.a5 - turn + way * 34 - 28 * o], SLIM);
        const fur = hide(b, n), tone = TONES[i];
        out.push({ role: "line", points: fur, wide: RIM }, { role: "base", points: fur },
            { role: tone, points: blaze(b, FLAME, lit, n, 0.84) }, { role: tone === "pale" ? "none" : "heart", points: blaze(b, CORE, lit, n, 0.84) });
    }
    return flipped(out, f);
}

/** @param {Part[]} list @param {Figure} f @returns {Part[]} */
function flipped(list, f) {
    return f.flip === -1 ? list.map(p => Object.assign({}, p, { points: p.points.map(q => /** @type {P} */ ([-q[0], q[1]])) })) : list;
}

/** @type {Record<string, Record<string, string>>} */
export const LOOKS = {
    dark: {
        base: "#000000", line: "#313131", ear: "#f5f5f7", nose: "#313131", pale: "#f5f5f7", heart: "#f5f5f7", slit: "#000000",
        needs: "#ff9f0a", done: "#30d158", failed: "#ff453a", quiet: "#66d4cf", sound: "#64d2ff", muted: "#8e8e93", night: "#5e5ce6", star: "#ffd60a"
    },
    light: {
        base: "#f6f6f6", line: "#cbcbcb", ear: "#c2c2c4", nose: "#1e1e20", pale: "#1e1e20", heart: "#f6f6f6", slit: "#1e1e20", glint: "#f6f6f6",
        needs: "#e8690b", done: "#12a53d", failed: "#c2000a", quiet: "#00726e", sound: "#006e90", muted: "#66656a", night: "#5652dc", star: "#885d00"
    }
};

/** @param {Part[]} list @param {Record<string, string>} look @param {string} tone */
export function drawing(list, look, tone) {
    const fill = Object.assign({}, look, { tone: look[tone], eye: look[tone] });
    return list.filter(p => p.points.length && fill[p.role]).map(o => {
        const d = "M" + o.points.map(q => q.map(v => +v.toFixed(2)).join(" ")).join("L") + "Z", c = fill[o.role];
        return `<path d="${d}" fill="${c}"${o.wide ? ` stroke="${c}" stroke-width="${2 * o.wide}" stroke-linejoin="round"` : ""}/>`;
    }).join("");
}

/** @param {string} name @param {string} look */
export function svg(name, look) {
    const f = POSES[name], mood = MOODS[name];
    return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${-SPAN / 2} 0 ${SPAN} ${TALL}">${drawing(fan(f, 12).concat(parts(f, mood, 12)), LOOKS[look], mood.tone)}</svg>`;
}
