// @ts-check

/** @typedef {[number, number]} P */
/** @typedef {{ fold: number, tilt: number, blink: number, feel: number, shear: number, spark: number, gaze: number, tail: number }} Figure */
/** @typedef {{ role: string, points: P[] }} Part */
/** @typedef {{ tone: string, tall: boolean, happy: boolean }} Mood */

export const SPAN = 32;
export const ECHO_SPAN = 52;
export const HANG = 12.4;
export const PEEK = 7;
export const FOOT = 14;
export const TALL = 31;
export const PARTS = 11;
export const RIMS = 6;
export const ECHO_PARTS = 6;
export const ECHO_ALPHA = 0.42;

export const KEYS = /** @type {(keyof Figure)[]} */ (["fold", "tilt", "blink", "feel", "shear", "spark", "gaze", "tail"]);

/** @param {number} fold @param {number} tilt @param {number} blink @param {number} feel @param {number} gaze @returns {Figure} */
function pose(fold, tilt, blink, feel, gaze) { return { fold, tilt, blink, feel, shear: 0, spark: 0, gaze, tail: 0 }; }

/** @type {Record<string, Figure>} */
export const POSES = {
    rest: pose(0, 0, 0, 0, 0),
    peek: pose(0.42, -14, 0, -1, 1),
    listen: pose(-0.1, 5, 0, -3, -0.5),
    work: pose(0.62, 0, 0.55, 2, 0),
    needs: pose(0.16, -7, 0, -2, 0),
    done: pose(-0.12, 0, 1, 0, 0),
    sleep: pose(0.86, 7, 1, 3, 0)
};
/** @type {Record<string, Mood>} */
export const MOODS = {
    rest: { tone: "ink", tall: false, happy: false },
    peek: { tone: "ink", tall: false, happy: false },
    listen: { tone: "ink", tall: true, happy: false },
    work: { tone: "ink", tall: false, happy: false },
    needs: { tone: "needs", tall: true, happy: false },
    done: { tone: "done", tall: false, happy: true },
    sleep: { tone: "ink", tall: false, happy: false }
};

const ORDER = ["rest", "peek", "listen", "work", "needs", "done", "sleep"];
/** @param {number[][]} rows */
function board(rows) {
    return rows.map(([at, p, fold, tilt, blink, feel, shear, spark, gaze, tail]) =>
        ({ at: at / 1000, pose: ORDER[p], figure: /** @type {Figure} */ ({ fold, tilt, blink, feel, shear, spark, gaze, tail }) }));
}
export const TURN = board([
    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    [25, 0, 0.04, 0, 0, -1, 0, 0, 0, 0],
    [50, 0, 0.15, -2, 0.25, -2, 0.1, 0, 0, 0],
    [80, 0, 0.37, -5, 0.7, -2, 0.18, 0, 0, 0],
    [112, 0, 0.52, -8, 1, -1, 0.29, 0, 0, 0],
    [140, 0, 0.39, -6, 0.6, -2, 0.29, 0, 1, 0],
    [170, 2, 0.12, 0, 0.23, -3, 0.17, 0, 1, 0],
    [200, 2, -0.15, 6, 0, -3, 0.06, 0, 0.5, 0],
    [240, 2, -0.12, 5.5, 0, -3, 0, 0, -0.25, 0],
    [280, 2, -0.1, 5, 0, -3, 0, 0, -0.5, 0]
]);
export const RARE = board([
    [0, 3, 0.62, 0, 0.55, 2, 0, 0, 0, 0],
    [110, 0, 0.42, -6, 0.34, 1, 0.28, 0, 0, 0],
    [240, 0, 0.68, -9, 0.65, 2, 0.19, 0, 0, 0],
    [390, 0, 0.92, -3, 0.98, 2, 0, 0, 0, 0],
    [510, 0, 0.99, 0, 1, 2, 0, 0, 0, 0],
    [540, 5, -0.38, 0, 1, -2, 0, 1, 0, 6],
    [600, 5, -0.18, 0, 1, -1, 0, 0.76, 0, 9],
    [710, 5, 0.21, 0, 1, 1, 0, 0.34, 0, 2],
    [850, 5, -0.04, 0, 1, 0, 0, 0, 0, 0],
    [1020, 5, -0.12, 0, 1, 0, 0, 0, 0, 0]
]);

/** @param {number} v @param {number} lo @param {number} hi */
export function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)); }

const RAD = Math.PI / 180;
/** @param {P} p @param {number} deg @returns {P} */
function spin(p, deg) {
    const c = Math.cos(deg * RAD), s = Math.sin(deg * RAD);
    return [p[0] * c - p[1] * s, p[0] * s + p[1] * c];
}

/** @param {P} a @param {P} q @param {P} b @param {number} n @returns {P[]} */
function bend(a, q, b, n) {
    return Array.from({ length: n }, (_, i) => {
        const t = (i + 1) / n, u = 1 - t;
        return /** @type {P} */ ([u * u * a[0] + 2 * u * t * q[0] + t * t * b[0], u * u * a[1] + 2 * u * t * q[1] + t * t * b[1]]);
    });
}

/** @type {P[]} */
const LOWER = [/** @type {P} */ ([3.8, 1]), ...bend([3.8, 1], [13, -1], [12, 6], 8), ...bend([12, 6], [11, 11], [5, 13], 7), ...bend([5, 13], [6, 10], [3.8, 6], 5)];
/** @type {P[]} */
const UPPER = [/** @type {P} */ ([3, -2]), ...bend([3, -2], [10, -6], [15, -12], 8), ...bend([15, -12], [17, 4], [12, 6], 10), [3, 2]];
/** @type {P[]} */
const CREASE = [/** @type {P} */ ([3, 2]), [12, 6], ...bend([12, 6], [6, 6], [3, 5.2], 6)];
/** @type {P[]} */
const FACE = Array.from({ length: 32 }, (_, i) => /** @type {P} */ ([4.85 * Math.cos(i * Math.PI / 16), 1 + 6.2 * Math.sin(i * Math.PI / 16)]));

/** @param {P[]} line @param {number} wide @returns {P[]} */
function stroke(line, wide) {
    const r = wide / 2, over = [], under = [];
    for (let i = 0; i < line.length; i++) {
        const a = line[Math.max(0, i - 1)], b = line[Math.min(line.length - 1, i + 1)];
        const dx = b[0] - a[0], dy = b[1] - a[1], d = Math.hypot(dx, dy) || 1;
        over.push(/** @type {P} */ ([line[i][0] - dy / d * r, line[i][1] + dx / d * r]));
        under.push(/** @type {P} */ ([line[i][0] + dy / d * r, line[i][1] - dx / d * r]));
    }
    /** @param {P} at @param {P} from @returns {P[]} */
    const cap = (at, from) => [60, 30, 0, -30, -60].map(d => {
        const dir = Math.atan2(at[1] - from[1], at[0] - from[0]) + d * RAD;
        return /** @type {P} */ ([at[0] + r * Math.cos(dir), at[1] + r * Math.sin(dir)]);
    });
    return over.concat(cap(line[line.length - 1], line[line.length - 2]), under.reverse(), cap(line[0], line[1]));
}

/** @param {P} at @param {number} w @param {number} h @returns {P[]} */
function pill(at, w, h) {
    const r = Math.min(w, h) / 2;
    return Array.from({ length: 20 }, (_, i) => {
        const a = (i + 0.5) * Math.PI / 10, c = Math.cos(a), s = Math.sin(a);
        return /** @type {P} */ ([at[0] + c * r + Math.sign(c) * (w / 2 - r), at[1] + s * r + Math.sign(s) * (h / 2 - r)]);
    });
}

const SIDES = [1, -1];
/** @param {number} fold @param {number} open @param {number} shear @param {number} scale @param {number} tilt @returns {Part[]} */
function wings(fold, open, shear, scale, tilt) {
    /** @type {Part[]} */
    const out = [];
    for (const m of SIDES) {
        const f = fold + shear * m;
        /** @param {P} p @returns {P} */
        const set = p => {
            const q = spin([(p[0] - 3) * (1 - 0.56 * f), p[1] * (1 + 0.09 * f)], -6 * f + open);
            return spin([m * (q[0] + 3) * scale, q[1] * scale], tilt);
        };
        out.push({ role: "shade", points: LOWER.map(set) }, { role: "ink", points: UPPER.map(set) }, { role: "base", points: CREASE.map(set) });
    }
    return out;
}

/**
 * @param {Figure} f
 * @param {Mood} mood
 * @param {number} [reach]
 * @returns {Part[]}
 */
export function parts(f, mood, reach = 0) {
    /** @type {Part[]} */
    const out = wings(f.fold, f.tail, f.shear, 1, f.tilt);
    const s = Math.sin(f.tilt * RAD), c = Math.cos(f.tilt * RAD);
    for (const m of SIDES) {
        const x = 4 + 0.3 * f.feel, y = -12 + f.feel, held = reach > 0 ? Math.min(y, (-reach - m * x * s) / c) : y;
        /** @type {P} */
        const root = [1.5, -3];
        const line = [root, ...bend(root, [1.6 + 0.3 * (y - held), -8], [x, held], 7)];
        out.push({ role: "ink", points: stroke(line, 1.55).map(p => spin([m * p[0], p[1]], f.tilt)) });
    }
    out.push({ role: "base", points: FACE.map(p => spin(p, f.tilt)) });
    const shut = f.blink > 0.82;
    for (const m of SIDES) {
        const x = 2.04 * m + 0.8 * f.gaze, y = 0.35;
        /** @type {P} */
        const from = [x - 1.25, y];
        const eye = shut ? stroke([from, ...bend(from, [x, y + (mood.happy ? -2.4 : 1.2)], [x + 1.25, y], 8)], 1.35)
            : pill([x, y], 2.08, Math.max(1.4, (mood.tall ? 5 : 4) * (1 - f.blink)));
        out.push({ role: "tone", points: eye.map(p => spin(p, f.tilt)) });
    }
    return out;
}

/** @param {number} spark @param {number} tilt @returns {Part[]} */
export function echo(spark, tilt) { return spark > 0 ? wings(-0.12, 13, 0, 1.08 + 0.31 * spark, tilt) : []; }

/**
 * @param {Figure} f
 * @param {Mood} mood
 * @param {{ ink: string, shade: string, base: string, tone?: string }} look
 */
export function drawing(f, mood, look) {
    /** @type {Record<string, string>} */
    const fill = { ink: look.ink, shade: look.shade, base: look.base, tone: look.tone || look.ink };
    /** @param {Part[]} list */
    const paint = list => list.map(o => `<path d="M${o.points.map(q => q.map(v => +v.toFixed(2)).join(" ")).join("L")}Z" fill="${fill[o.role]}"/>`).join("");
    const behind = echo(f.spark, f.tilt);
    return (behind.length ? `<g opacity="${+(ECHO_ALPHA * f.spark).toFixed(3)}">${paint(behind)}</g>` : "") + paint(parts(f, mood));
}

const NIGHT = { ink: "#f5f5f7", shade: "#a3a3ab", base: "#050507" }, DAY = { ink: "#1e1e20", shade: "#7b7b80", base: "#f6f6f6" };
/** @type {Record<string, { ink: string, shade: string, base: string, tones: Record<string, string> }>} */
export const LOOKS = {
    dark: Object.assign({}, NIGHT, { tones: { needs: "#ff9f0a", done: "#30d158" } }),
    light: Object.assign({}, DAY, { tones: { needs: "#a04500", done: "#007026" } })
};

/** @param {string} name @param {string} look */
export function svg(name, look) {
    const l = LOOKS[look], mood = MOODS[name];
    return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="-20 -20 40 40">${drawing(POSES[name], mood, Object.assign({}, l, { tone: l.tones[mood.tone] }))}</svg>`;
}
