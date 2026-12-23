// @ts-check
import { ECHO_SPAN, FOOT, HANG, KEYS, MOODS, PEEK, POSES, RARE, TALL, TURN, clamp } from "./mothShape.mjs";

/** @typedef {import("./mothShape.mjs").Figure} Figure */
/** @typedef {{ x: number, v: number, to: number }} Sprung */
/** @typedef {{ at: number, pose: string, figure: Figure }} Frame */
/** @typedef {{ day: string, hoverDay: string, finishes: number[], visitAt: number, said: Record<string, number> }} Memory */
/** @typedef {{ kind: string, key?: string, seconds?: number, failed?: boolean, verified?: boolean }} Happening */
/** @typedef {{ pose: string, act: string, hold: number, rank: number }} Cue */
/** @typedef {{ x: number, y: number, w: number, h: number }} Box */

export const FINISH_S = 1.4;
export const SPRINGS = { drop: [1069, 57.5], quick: [3329, 115] };
const AIR = [210, 9], SWAY_MAX = 1;
const REST_AT = 0.01;
const MIRRORED = ["tilt", "gaze", "shear"];

/** @param {Frame[]} frames */
function track(frames) {
    /** @type {Record<string, number[]>} */
    const slopes = {};
    for (const k of KEYS) {
        const v = frames.map(f => f.figure[k]);
        const rise = v.slice(1).map((y, i) => (y - v[i]) / (frames[i + 1].at - frames[i].at));
        slopes[k] = v.map((_, i) => i === 0 || i === v.length - 1 || rise[i - 1] * rise[i] <= 0 ? 0 : 2 * rise[i - 1] * rise[i] / (rise[i - 1] + rise[i]));
    }
    return { frames, slopes, long: frames[frames.length - 1].at };
}
/** @type {Record<string, ReturnType<typeof track>>} */
const TRACKS = { turn: track(TURN), finish: track(RARE) };

/** @param {string} name @param {number} t */
export function sample(name, t) {
    const { frames, slopes, long } = TRACKS[name];
    const at = clamp(t, 0, long);
    let i = 0;
    while (i < frames.length - 2 && frames[i + 1].at <= at) i++;
    const a = frames[i], b = frames[i + 1], w = b.at - a.at, u = (at - a.at) / w;
    /** @type {Record<string, number>} */
    const x = {};
    /** @type {Record<string, number>} */
    const v = {};
    for (const k of KEYS) {
        const p = a.figure[k], q = b.figure[k], m = slopes[k][i] * w, n = slopes[k][i + 1] * w;
        if (k === "spark" && p === 0) { x[k] = at >= b.at ? q : 0; v[k] = 0; continue; }
        x[k] = p + u * m + u * u * (3 * (q - p) - 2 * m - n) + u * u * u * (2 * (p - q) + m + n);
        v[k] = (m + 2 * u * (3 * (q - p) - 2 * m - n) + 3 * u * u * (2 * (p - q) + m + n)) / w;
    }
    return { pose: at >= b.at ? b.pose : a.pose, x, v };
}

export function hidden() { return -FOOT - 1; }

export function create() {
    /** @type {Record<string, Sprung>} */
    const figure = {};
    /** @type {Record<string, Sprung>} */
    const carry = {};
    for (const k of KEYS) {
        figure[k] = { x: POSES.work[k], v: 0, to: POSES.work[k] };
        carry[k] = { x: 0, v: 0, to: 0 };
    }
    return {
        pose: "work", eyes: "work", out: false, side: 1, depth: { x: hidden(), v: 0, to: hidden() },
        air: 0, gale: 0, figure, carry, act: "", clock: 0, turned: false, still: true
    };
}
/** @typedef {ReturnType<typeof create>} Body */

/** @param {Body} b @param {string} pose */
function wear(b, pose) {
    b.pose = POSES[pose] ? pose : "rest";
    for (const k of KEYS) b.figure[k].to = POSES[b.pose][k] * (MIRRORED.includes(k) ? b.side : 1);
    b.still = false;
}
/** @param {Body} b */
function drop(b) {
    b.act = "";
    b.figure.spark.x = 0;
    b.figure.spark.v = 0;
    b.eyes = b.pose;
}

/** @param {Body} b @param {string} act */
function play(b, act) {
    b.act = act;
    b.clock = 0;
    const from = sample(act, 0);
    for (const k of KEYS) {
        const m = MIRRORED.includes(k) ? b.side : 1;
        b.carry[k].x = b.figure[k].x - from.x[k] * m;
        b.carry[k].v = b.figure[k].v - from.v[k] * m;
    }
}

/** @param {Body} b @param {string} pose @param {string} act @param {number} side */
export function come(b, pose, act, side) {
    drop(b);
    if (!b.out) b.side = side < 0 ? -1 : 1;
    b.out = true;
    b.turned = false;
    wear(b, pose);
    b.depth.to = b.pose === "peek" ? PEEK : HANG;
    if (act === "finish") play(b, act);
    else if (["listen", "needs", "done"].includes(b.pose)) play(b, "turn");
}

/** @param {Body} b */
export function leave(b) {
    drop(b);
    wear(b, "peek");
    b.eyes = "peek";
    b.out = false;
    b.depth.to = hidden();
}

/** @param {Body} b @param {number} side */
export function turn(b, side) {
    if (!b.out || b.act || b.turned || b.pose !== "peek") return false;
    b.side = side < 0 ? -1 : 1;
    wear(b, "listen");
    play(b, "turn");
    b.turned = true;
    b.depth.to = HANG;
    return true;
}

/** @param {Body} b @param {number} force */
export function gust(b, force) {
    if (!b.out || !Number.isFinite(force) || Math.abs(force) < 0.2) return;
    b.gale += clamp(force, -9, 9);
    b.still = false;
}

/** @param {Sprung} s @param {number[]} give @param {number} h */
function pull(s, give, h) {
    s.v += (-give[0] * (s.x - s.to) - give[1] * s.v) * h;
    s.x += s.v * h;
}

/** @param {Body} b @param {number} h */
function perform(b, h) {
    const s = sample(b.act, b.clock);
    if (b.act === "turn" && (b.clock >= TRACKS.turn.long || (b.pose !== "listen" && s.pose === "listen"))) { b.act = ""; b.eyes = b.pose; return; }
    b.eyes = s.pose;
    for (const k of KEYS) {
        const m = MIRRORED.includes(k) ? b.side : 1, was = b.carry[k];
        pull(was, SPRINGS.quick, h);
        b.figure[k].x = s.x[k] * m + was.x;
        b.figure[k].v = s.v[k] * m + was.v;
    }
}

/**
 * @param {Body} b
 * @param {number} dt
 * @param {number} [push]
 */
export function step(b, dt, push = 0) {
    let left = clamp(Number.isFinite(dt) ? dt : 0, 0, 0.1);
    const wind = clamp(Number.isFinite(push) ? push : 0, -160, 160);
    while (left > 1e-6) {
        const h = Math.min(left, 0.002);
        left -= h;
        b.clock += h;
        pull(b.depth, b.out ? SPRINGS.drop : SPRINGS.quick, h);
        if (b.act) perform(b, h);
        if (!b.act) for (const k of KEYS) pull(b.figure[k], SPRINGS.quick, h);
        b.gale += (-AIR[0] * b.air - AIR[1] * b.gale - wind) * h;
        b.air += b.gale * h;
        if (Math.abs(b.air) > SWAY_MAX) { b.air = Math.sign(b.air) * SWAY_MAX; b.gale *= -0.2; }
    }
    if (settled(b, wind)) rest(b); else b.still = false;
    return b;
}

/** @param {Body} b */
export function finished(b) { return b.act === "finish" && b.clock >= FINISH_S; }
/** @param {Body} b */
export function gone(b) { return !b.out && b.depth.x <= hidden() + 1; }

/** @param {Body} b @param {number} wind */
function settled(b, wind) {
    if (b.act || Math.abs(wind) > 0.5) return false;
    const calm = /** @param {Sprung} s @param {number} near */ (s, near) => Math.abs(s.x - s.to) < near && Math.abs(s.v) < near * 30;
    return calm(b.depth, 0.05) && calm({ x: b.air, v: b.gale, to: 0 }, REST_AT) && KEYS.every(k => calm(b.figure[k], k === "tilt" ? 0.1 : REST_AT));
}

/** @param {Body} b */
export function rest(b) {
    b.act = "";
    b.eyes = b.pose;
    b.depth.x = b.depth.to; b.depth.v = 0;
    b.air = 0; b.gale = 0;
    for (const k of KEYS) { b.figure[k].x = b.figure[k].to; b.figure[k].v = 0; }
    b.still = true;
    return b;
}

/** @param {Body} b @returns {Figure} */
export function figureOf(b) {
    /** @type {Record<string, number>} */
    const f = {};
    for (const k of KEYS) f[k] = b.figure[k].x;
    f.shear += b.air * 0.3;
    f.tilt += b.air * 4;
    f.blink = clamp(f.blink, 0, 1);
    f.spark = clamp(f.spark, 0, 1);
    return /** @type {Figure} */ (f);
}
/** @param {Body} b */
export function moodOf(b) { return MOODS[b.eyes]; }

/** @type {Record<string, { small: number, big: number, most: number, apart: number, smallApart: number }>} */
const TEMPER = {
    quiet: { small: 600, big: 600, most: 3, apart: 45 * 60000, smallApart: 10 * 60000 },
    lively: { small: 60, big: 300, most: 5, apart: 20 * 60000, smallApart: 120000 }
};
const HOLD = { hover: 1500, needs: 5000, done: 1400 };
const SAID_FOR = 10 * 60000;

/** @param {Record<string, number>} all @param {(v: number) => boolean} keep */
function only(all, keep) {
    /** @type {Record<string, number>} */
    const kept = {};
    for (const k of Object.keys(all)) if (keep(all[k])) kept[k] = all[k];
    return kept;
}

/** @returns {Memory} */
export function blank() { return { day: "", hoverDay: "", finishes: [], visitAt: 0, said: {} }; }

/** @param {string} text @returns {Memory} */
export function recall(text) {
    try {
        const o = JSON.parse(text);
        if (!o || typeof o !== "object") return blank();
        const said = o.said && typeof o.said === "object" && !Array.isArray(o.said) ? o.said : {};
        return {
            day: String(o.day || ""), hoverDay: String(o.hoverDay || ""), visitAt: Number(o.visitAt) || 0,
            finishes: Array.isArray(o.finishes) ? o.finishes.map(Number).filter(Number.isFinite) : [],
            said: only(said, v => Number.isFinite(v))
        };
    } catch (e) { return blank(); }
}

/** @param {number} now */
export function dayOf(now) {
    const d = new Date(now);
    return [d.getFullYear(), d.getMonth() + 1, d.getDate()].join("-");
}

/**
 * @param {Record<string, boolean>} c
 * @returns {string}
 */
export function blocked(c) {
    return ["sharing", "recording", "film", "away", "muted", "voice"].find(k => c[k]) || "";
}
/** @param {string} why */
export function atOnce(why) { return ["sharing", "recording", "film", "away"].includes(why); }

/**
 * @param {string} level
 * @param {Memory} memory
 * @param {Happening} news
 * @param {string} barred
 * @param {number} now
 * @returns {{ cue: Cue | null, memory: Memory, why: string }}
 */
export function decide(level, memory, news, barred, now) {
    const temper = TEMPER[level];
    /** @param {string} why */
    const no = why => ({ cue: null, memory, why });
    if (!temper) return no("off");
    const today = dayOf(now);
    const m = Object.assign({}, memory, { day: today, finishes: memory.finishes.filter(t => dayOf(t) === today && t <= now),
        said: only(memory.said, t => now - t < SAID_FOR && t <= now) });
    if (barred) return no(barred);
    if (news.kind === "hover") {
        if (m.hoverDay === today) return no("met today");
        return { cue: { pose: "peek", act: "", hold: HOLD.hover, rank: 1 }, memory: Object.assign({}, m, { hoverDay: today, visitAt: now }), why: "" };
    }
    if (news.kind === "needs") {
        const key = String(news.key || "");
        if (!key || m.said[key]) return no("said");
        return { cue: { pose: "needs", act: "", hold: HOLD.needs, rank: 3 }, memory: Object.assign({}, m, { said: Object.assign({}, m.said, { [key]: now }), visitAt: now }), why: "" };
    }
    if (news.kind === "done") {
        const took = Number(news.seconds) || 0;
        if (news.failed) return no("failed");
        const last = m.finishes.length ? Math.max(...m.finishes) : -Infinity;
        if (news.verified && took >= temper.big && m.finishes.length < temper.most && now - last >= temper.apart)
            return { cue: { pose: "done", act: "finish", hold: 0, rank: 2 }, memory: Object.assign({}, m, { finishes: m.finishes.concat([now]), visitAt: now }), why: "" };
        if (took >= temper.small && now - m.visitAt >= temper.smallApart)
            return { cue: { pose: "done", act: "", hold: HOLD.done, rank: 2 }, memory: Object.assign({}, m, { visitAt: now }), why: "" };
        return no(took < temper.small ? "short" : "enough");
    }
    return no("unknown");
}

/** @param {Cue | null} showing @param {Cue} next */
export function takes(showing, next) { return !showing || next.rank >= showing.rank; }

/**
 * @param {Record<string, { state: string, from: number }> | null} before
 * @param {{ key: string, state: string }[]} sessions
 * @param {number} now
 * @returns {{ seen: Record<string, { state: string, from: number }>, news: Happening[] }}
 */
export function follow(before, sessions, now) {
    /** @type {Record<string, { state: string, from: number }>} */
    const seen = {};
    /** @type {Happening[]} */
    const news = [];
    for (const s of sessions || []) {
        if (!s || !s.key) continue;
        const was = before ? before[s.key] : null;
        const from = was && (was.state === s.state || (was.state === "needs" && s.state === "working") || (was.state === "working" && s.state === "needs")) ? was.from : now;
        seen[s.key] = { state: s.state, from };
        if (!before || !was || was.state === s.state) {
            if (before && !was && s.state === "needs") news.push({ kind: "needs", key: s.key });
            continue;
        }
        if (s.state === "needs") news.push({ kind: "needs", key: s.key });
        else if (s.state === "done" && (was.state === "working" || was.state === "needs"))
            news.push({ kind: "done", key: s.key, seconds: (now - was.from) / 1000 });
    }
    return { seen, news };
}

/** @param {number} edge @param {number} unit */
export function besideX(edge, unit) { return edge + ECHO_SPAN * unit / 2; }

/** @param {Box} a @param {Box} b */
function meets(a, b) { return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h; }

/**
 * @param {{ lip: number, mid: number, edge: number, wide: number, stripH: number, unit: number, windows: Box[] | null }} o
 * @returns {string}
 */
export function seat(o) {
    const w = ECHO_SPAN * o.unit;
    const under = { x: o.mid - w / 2, y: o.lip, w, h: TALL * o.unit };
    if (o.windows && !o.windows.some(b => meets(b, under))) return "under";
    return TALL * o.unit <= o.stripH && besideX(o.edge, o.unit) + w / 2 <= o.wide ? "strip" : "";
}
