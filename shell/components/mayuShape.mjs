// @ts-check

/** @typedef {[number, number]} P */
/** @typedef {{ lift: number, ant: number, eye: number, lid: number, pupil: number, smile: number, look: number, up: number, tilt: number, sweep: number, burst: number }} Figure */
/** @typedef {{ role: string, alpha: number, line: number, glow: number, points: P[] }} Facet */

export const SPAN = 104;
export const TALL = 77;
export const PARTS = 28;
export const SPARKS = 9;
const SPLINTERS = SPARKS - 2;

const RAD = Math.PI / 180;
/** @type {P} */
const SHOULDER = [1.5, 9];
/** @type {P} */
const WAIST = [0, 14];
/** @type {{ points: P[], facing: number, order: number }[]} */
const HOOD = [
    { points: [SHOULDER, [13, 17], [27, 34], [36, 53]], facing: 15, order: 0 },
    { points: [SHOULDER, [36, 53], [29, 60], [18, 60]], facing: 62, order: 1 },
    { points: [SHOULDER, [18, 60], [9, 65], [0.6, 64], [0.6, 14]], facing: 112, order: 2 }
];
/** @type {P[]} */
const HOOD_EDGE = [SHOULDER, [13, 17], [27, 34], [36, 53], [29, 60], [18, 60], [9, 65], [0.6, 64], [0.6, 14]];
/** @type {{ points: P[], alpha: number }[]} */
const VEIL = [
    { points: [[0, 10], [13, 17], [27, 33], [31, 46], [22, 50], [0, 34]], alpha: 0.4 },
    { points: [[31, 46], [26, 58], [19, 66], [16, 54], [22, 50]], alpha: 0.52 },
    { points: [[19, 66], [13, 73], [0, 57], [0, 52], [16, 54]], alpha: 0.36 }
];
/** @type {P[]} */
const FACE = [[0, 27], [9, 29], [17, 35], [21.5, 44], [20.5, 53], [14, 60], [6, 62], [0, 60]];
/** @type {P[]} */
const VEIL_EDGE = [[0, 10], [13, 17], [27, 33], [31, 46], [26, 58], [13, 73], [0, 57]];

/** @type {Figure} */
const STILL = { lift: 38, ant: 0, eye: 1, lid: 1, pupil: 0, smile: 0, look: 0, up: 0, tilt: 0, sweep: -9, burst: -9 };
/** @type {Record<string, Figure & { tone: string }>} */
export const POSES = {
    rest: Object.assign({}, STILL, { tone: "ink" }),
    peek: Object.assign({}, STILL, { lift: 27, tilt: -6, tone: "ink" }),
    listen: Object.assign({}, STILL, { lift: 44, ant: 1, tilt: 7, tone: "listen" }),
    think: Object.assign({}, STILL, { lift: 34, ant: 0.35, look: 1, up: 1, tilt: -4, tone: "think" }),
    speak: Object.assign({}, STILL, { lift: 41, ant: 0.5, tone: "think" }),
    work: Object.assign({}, STILL, { lift: 31, lid: 0.5, sweep: 3, tone: "ink" }),
    needs: Object.assign({}, STILL, { lift: 64, ant: 0.9, eye: 1.5, pupil: 0.5, tone: "needs" }),
    done: Object.assign({}, STILL, { lift: 55, ant: 0.7, eye: 1.25, smile: 1, tone: "done" }),
    sleep: Object.assign({}, STILL, { lift: 0, ant: -0.25, lid: 0.1, tone: "ink" })
};

/** @param {number} v @param {number} lo @param {number} hi */
export function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)); }

/** @param {P} p @param {P} o @param {number} a @returns {P} */
function turn(p, o, a) {
    const c = Math.cos(a), s = Math.sin(a), x = p[0] - o[0], y = p[1] - o[1];
    return [o[0] + x * c + y * s, o[1] - x * s + y * c];
}

/** @param {P[]} points @param {number} side @returns {P[]} */
function mirror(points, side) { return points.map(([x, y]) => /** @type {P} */ ([side * x, y])); }

/** @param {number} cx @param {number} cy @param {number} rx @param {number} ry @returns {P[]} */
function pill(cx, cy, rx, ry) {
    const r = Math.min(rx, ry);
    return Array.from({ length: 24 }, (_, i) => {
        const a = (i + 0.5) * Math.PI / 12, c = Math.cos(a), d = Math.sin(a);
        return /** @type {P} */ ([cx + c * r + Math.sign(c) * (rx - r), cy + d * r + Math.sign(d) * (ry - r)]);
    });
}

/** @param {number} cx @param {number} cy @param {number} rx @param {number} rise @param {number} thick @returns {P[]} */
function grin(cx, cy, rx, rise, thick) {
    /** @type {P[]} */
    const top = [];
    /** @type {P[]} */
    const under = [];
    for (let i = 0; i <= 9; i++) {
        const u = i / 9 * 2 - 1, bow = 1 - Math.abs(u) ** 2.6;
        top.push([cx + u * (rx + thick / 2), cy + thick * 0.35 - bow * (rise + thick * 0.35)]);
        under.push([cx + u * (rx - thick / 2), cy + thick * 0.35 - bow * (rise - thick * 0.65)]);
    }
    return top.concat(under.reverse());
}

/** @param {number} raised @returns {P[]} */
function curl(raised) {
    const long = 19 + raised * 3, from = (4 + raised * 50) * RAD, bend = (34 - raised * 14) * RAD;
    /** @type {P[]} */
    const over = [];
    /** @type {P[]} */
    const under = [];
    let x = 1.5, y = 7;
    for (let i = 0; i <= 8; i++) {
        const u = i / 8, a = from + bend * u, w = 1 + 1.5 * u * u;
        over.push([x - Math.sin(a) * w, y - Math.cos(a) * w]);
        under.push([x + Math.sin(a) * w, y + Math.cos(a) * w]);
        x += Math.cos(a) * long / 8;
        y -= Math.sin(a) * long / 8;
    }
    const a = from + bend, tip = [x - Math.cos(a) * long / 8, y + Math.sin(a) * long / 8];
    const cap = [60, 0, -60].map(d => /** @type {P} */ ([tip[0] + 2.5 * Math.cos(a + d * RAD), tip[1] - 2.5 * Math.sin(a + d * RAD)]));
    return over.concat(cap, under.reverse());
}

/**
 * @param {Figure} f
 * @param {number} [sway]
 * @returns {Facet[]}
 */
export function facets(f, sway = 0) {
    /** @type {Facet[]} */
    const out = [];
    const lifts = [clamp(f.lift - sway, 0, 82), clamp(f.lift + sway, 0, 82)];
    const sides = [-1, 1];
    /** @param {P[]} points @param {number} i @returns {P[]} */
    const veil = (points, i) => {
        const lift = lifts[i];
        const fan = clamp((lift - 34) / 30, 0, 1.1);
        const wide = 0.86 + 0.14 * clamp(lift / 34, 0, 1) + 0.3 * fan;
        return mirror(points.map(p => p[0] === 0 ? p : turn([p[0] * wide, p[1]], WAIST, fan * 10 * RAD)), sides[i]);
    };
    sides.forEach((_, i) => out.push({ role: "base", alpha: 1, line: 3.2, glow: 0, points: veil(VEIL_EDGE, i) }));
    sides.forEach((_, i) => VEIL.forEach(v => out.push({ role: "ink", alpha: v.alpha, line: 0, glow: 0, points: veil(v.points, i) })));
    out.push({ role: "base", alpha: 1, line: 0, glow: 0, points: veil(FACE, 0).concat(veil(FACE, 1).reverse()) });
    const open = clamp((f.lift - 6) / 12, 0, 1);
    sides.forEach((_, i) => {
        const [c] = veil([[9.6, 46]], i);
        const cx = c[0] + f.look * 2.4, cy = c[1] - f.up * 3;
        const stare = clamp(f.pupil * 2, 0, 1);
        const rx = 4.9 * f.eye * open * (1 + 0.34 * stare), ry = 9 * f.eye * open * (1 - 0.18 * stare) * clamp(f.lid, 0.12, 1);
        const smiling = f.smile > 0.5;
        out.push({ role: "tone", alpha: open, line: 0, glow: 1, points: smiling ? grin(cx, cy + 2, rx, ry * 0.85, 3.6) : pill(cx, cy, rx, ry) });
        out.push({ role: "base", alpha: smiling ? 0 : 1, line: 0, glow: 0, points: pill(cx, cy, rx * clamp(f.pupil, 0, 0.8), ry * clamp(f.pupil, 0, 0.8)) });
    });
    sides.forEach((m, i) => {
        const a = lifts[i] * RAD;
        out.push({ role: "base", alpha: 1, line: 3.2, glow: 0, points: mirror(HOOD_EDGE.map(p => turn(p, SHOULDER, a)), m) });
        HOOD.forEach(h => {
            const along = m < 0 ? 2 - h.order : 3 + h.order;
            const lit = 0.6 + 0.36 * Math.cos((h.facing - lifts[i] * 0.85 - (m > 0 ? 14 : 32)) * RAD);
            const glint = Math.exp(-((f.sweep - along) ** 2) / 0.7);
            const flare = Math.exp(-((f.burst - (2 - h.order)) ** 2) / 0.9);
            out.push({ role: "ink", alpha: clamp(lit + 0.55 * glint + 0.7 * flare, 0.22, 1), line: 0, glow: flare, points: mirror(h.points.map(p => turn(p, SHOULDER, a)), m) });
        });
    });
    sides.forEach(m => {
        const feeler = curl(f.ant);
        out.push({ role: "base", alpha: 1, line: 3, glow: 0, points: mirror(feeler, m) });
        out.push({ role: "ink", alpha: 1, line: 0, glow: 0, points: mirror(feeler, m) });
    });
    out.push({ role: "base", alpha: 1, line: 2.4, glow: 0, points: [[0, -1], [5, 6.5], [0, 15], [-5, 6.5]] });
    out.push({ role: "ink", alpha: 0.78, line: 0, glow: 0, points: [[0, -1], [5, 6.5], [0, 15]] });
    out.push({ role: "ink", alpha: 1, line: 0, glow: 0, points: [[0, -1], [-5, 6.5], [0, 15]] });
    return f.tilt ? out.map(o => Object.assign(o, { points: o.points.map(p => turn(p, [0, 0], f.tilt * RAD)) })) : out;
}

/**
 * @param {number} t
 * @param {number} lift
 * @returns {Facet[]}
 */
export function burst(t, lift) {
    const live = t >= 0 && t < 0.42, out = live ? 1 - Math.exp(-t * 13) : 0;
    /** @type {Facet[]} */
    const echo = [-1, 1].map(m => ({
        role: "echo", alpha: live ? clamp(0.9 - t * 2.9, 0, 1) : 0, line: 1.8, glow: 1,
        points: mirror(HOOD_EDGE.map(p => turn(p, SHOULDER, lift * RAD)).map(([x, y]) => /** @type {P} */ ([x * (1 + 0.42 * out), 30 + (y - 30) * (1 + 0.42 * out)])), m)
    }));
    return echo.concat(Array.from({ length: SPLINTERS }, (_, i) => {
        const a = (12 + i * 156 / (SPLINTERS - 1)) * RAD, long = live ? (13 - (i % 2) * 5) * clamp(1 - t * 2.5, 0, 1) : 0;
        const near = 34 + 30 * out, ux = Math.cos(a), uy = Math.sin(a) * 0.86;
        /** @param {number} d @param {number} w @returns {P} */
        const at = (d, w) => [ux * d - uy * w, 34 + uy * d + ux * w];
        return { role: "tone", alpha: live ? clamp(1.3 - t * 3, 0, 1) : 0, line: 0, glow: 1, points: [at(near, 0), at(near + long * 0.35, 1.3), at(near + long, 0), at(near + long * 0.35, -1.3)] };
    }));
}

/**
 * @param {string} pose
 * @param {{ ink: string, base: string, tone?: string, thread?: number, burst?: number }} look
 */
export function svg(pose, look) {
    const p = POSES[pose] || POSES.rest, t = look.thread ?? 26;
    /** @type {Record<string, string>} */
    const fill = { ink: look.ink, base: look.base, tone: look.tone || look.ink };
    const parts = facets(p).concat(look.burst === undefined ? [] : burst(look.burst, p.lift)).filter(f => f.alpha > 0);
    const body = parts.map(f => `<path d="M${f.points.map(q => q.map(v => +v.toFixed(2)).join(" ")).join("L")}Z" fill="${f.role === "echo" ? "none" : fill[f.role]}"`
        + (f.alpha < 1 ? ` opacity="${+f.alpha.toFixed(3)}"` : "")
        + (f.line ? ` stroke="${f.role === "echo" ? fill.tone : look.base}" stroke-width="${f.line}" stroke-linejoin="round"` : "") + "/>").join("");
    return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${-SPAN / 2} ${-t} ${SPAN} ${t + TALL}"><path d="M0 ${-t}V0" stroke="${look.base}" stroke-width="4.4"/><path d="M0 ${-t}V0" stroke="${look.ink}" stroke-width="2"/>${body}</svg>`;
}

const NIGHT = { ink: "#ffffff", base: "#000000" };
/** @type {Record<string, { ink: string, base: string, tone?: string }>} */
export const EXPORT = {
    rest: NIGHT, peek: NIGHT, work: NIGHT, sleep: NIGHT,
    listen: Object.assign({}, NIGHT, { tone: "#7cc4ff" }), think: Object.assign({}, NIGHT, { tone: "#b7a5ff" }), speak: Object.assign({}, NIGHT, { tone: "#b7a5ff" }),
    needs: Object.assign({}, NIGHT, { tone: "#ff9f0a" }), done: Object.assign({}, NIGHT, { tone: "#30d158" })
};
