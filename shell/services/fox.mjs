// @ts-check
import { KEYS, MOODS, POSES, SPAN, TALL, clamp } from "./foxShape.mjs";

/** @typedef {import("./foxShape.mjs").Figure} Figure */
/** @typedef {{ x: number, v: number, to: number, next: number, wait: number, give: number[] }} Sprung */
/** @typedef {{ day: string, finishes: number[], visitAt: number, said: Record<string, number> }} Memory */
/** @typedef {{ kind: string, key?: string, seconds?: number, failed?: boolean, verified?: boolean, side?: number }} Happening */
/** @typedef {{ pose: string, act: string, hold: number, rank: number, lean?: number }} Cue */
/** @typedef {{ x: number, y: number, w: number, h: number }} Box */

export const SPRINGS = { drop: [1069, 57.5], quick: [3329, 115] };
export const HIT_S = 0.46;
export const FOLD_S = 1.02;
export const FINISH_S = 1.85;
export const SCORE = [{ at: 0, pose: "coil" }, { at: 0.32, pose: "crouch" }, { at: HIT_S, pose: "nine" }, { at: FOLD_S, pose: "done" }];
const BURST = [3000, 66], SWEEP = [[900, 48], [820, 44], [700, 38], [600, 32], [520, 27], [460, 23]], FALL = [760, 47];
const TAIL = ["rx", "ry", "long", "a0", "a1", "a2", "a3", "a4", "a5", "sink", "hip", "lit"];
const FANS = ["o1", "o2", "o3", "o4"];
const BODY_AFTER = 0.05, HEAD_AFTER = 0.12, CURL_AFTER = 0.055, TAIL_AFTER = 0.06, WAVE = 0.022;
const AIR = [256, 7.6], NOD = [1200, 48], TRAIL = [620, 34], SWAY_MAX = 1, REST_AT = 0.01, SWING_AT = 0.016;
export const SWING_DEG = 12;
const ANGLES = ["tilt", "earL", "earR", "a0", "a1", "a2", "a3", "a4", "a5"], LENGTHS = ["hx", "hy", "rx", "ry", "long", "sink"];

/** @param {string} k */
function near(k) { return ANGLES.includes(k) ? 0.3 : LENGTHS.includes(k) ? 0.06 : REST_AT; }
/** @param {string} k */
function springOf(k) {
    if (/^a\d$/.test(k)) return SWEEP[Number(k[1])];
    if (k === "ry" || k === "sink") return FALL;
    return ["blink", "wide", "lit", "tilt"].includes(k) ? SPRINGS.quick : SPRINGS.drop;
}

export function create() {
    /** @type {Record<string, Sprung>} */
    const figure = {};
    for (const k of KEYS) figure[k] = { x: POSES.gone[k], v: 0, to: POSES.gone[k], next: POSES.gone[k], wait: 0, give: springOf(k) };
    return { pose: "gone", eyes: "gone", out: false, flip: 1, air: 0, gale: 0, nod: { x: 0, v: 0 }, trail: { x: 0, v: 0 }, figure, act: "", clock: 0, beat: 0, turned: false, still: true };
}
/** @typedef {ReturnType<typeof create>} Body */

/** @param {Body} b @param {string} pose @param {(k: string) => number} [after] @param {(k: string) => number[]} [give] */
function wear(b, pose, after = () => 0, give = springOf) {
    b.pose = POSES[pose] ? pose : "rest";
    for (const k of KEYS) {
        const s = b.figure[k];
        s.next = POSES[b.pose][k];
        s.wait = after(k);
        s.give = give(k);
        if (!(s.wait > 0)) s.to = s.next;
    }
    b.still = false;
}

/** @param {Body} b @param {string} pose */
function strike(b, pose) {
    b.eyes = pose;
    if (pose === "nine") wear(b, pose, k => FANS.includes(k) ? (FANS.indexOf(k) + 1) * WAVE : 0, k => k === "blink" ? SPRINGS.quick : BURST);
    else if (pose === "done") wear(b, pose, k => FANS.includes(k) ? (3 - FANS.indexOf(k)) * WAVE : k === "long" ? WAVE * 9 : TAIL.includes(k) || k === "fan" ? WAVE * 6 : k === "blink" ? 0 : WAVE * 3, k => FANS.includes(k) ? SPRINGS.quick : springOf(k));
    else wear(b, pose);
}

/** @param {Body} b @param {string} pose @param {string} act @param {number} side @param {number} [toward] */
export function come(b, pose, act, side, toward = 0) {
    const fresh = !b.out && b.figure.ry.x < -20;
    if (!b.out && fresh) b.flip = toward || (side < 0 ? 1 : -1);
    b.out = true;
    b.turned = false;
    b.act = act === "finish" ? act : "";
    b.clock = 0;
    b.beat = 0;
    const first = b.act ? "coil" : pose;
    wear(b, first, k => !fresh ? 0 : !TAIL.includes(k) ? HEAD_AFTER : k === "sink" ? BODY_AFTER : k === "long" ? CURL_AFTER * 2 : /^a\d$/.test(k) && ["needs", "done"].includes(b.pose) ? CURL_AFTER : 0);
    b.eyes = b.pose;
    if (b.pose === "needs" && toward && toward !== b.flip) { b.figure.a4.to = b.figure.a4.next = -100; b.figure.a5.to = b.figure.a5.next = -150; }
    if (fresh) for (const k of ["hx", "size", "rx", "fan"]) { b.figure[k].x = b.figure[k].to = b.figure[k].next; b.figure[k].v = 0; }
    if (!b.act && b.pose !== "done") flick(b);
    if (fresh && !b.act) b.gale = TRACE * b.flip;
}

const HELLO_SPRING = [1700, 62], HELLO_TAIL = 0.05, HELLO_PUSH = 16, TRACE = 2.5;
/** @param {Body} b @param {number} lean */
export function hello(b, lean) {
    const fresh = !b.out && b.figure.ry.x < -20;
    come(b, "rest", "", -lean);
    if (!fresh) return;
    for (const k of KEYS) {
        const s = b.figure[k];
        s.wait = TAIL.includes(k) && k !== "sink" ? HELLO_TAIL : 0;
        if (["hy", "ry", "sink", "long"].includes(k)) s.give = HELLO_SPRING;
        if (!s.wait) s.to = s.next;
    }
    b.air = b.nod.x = b.trail.x = -lean;
    b.gale = HELLO_PUSH * lean;
}

/** @param {Body} b */
function flick(b) { b.figure.earR.v += 520; }

/** @param {Body} b */
export function leave(b) {
    const eyes = b.eyes, lids = b.figure.blink.next, open = b.figure.wide.next;
    b.act = "";
    b.out = false;
    const folded = FANS.every(k => b.figure[k].x < 0.1), late = Math.abs(b.figure.a4.x - 90) > 60 ? TAIL_AFTER * 2 : TAIL_AFTER;
    wear(b, "gone", k => k === "ry" ? late : k === "lit" ? late + 0.02 : k === "sink" ? folded ? TAIL_AFTER / 2 : late : 0,
        k => FANS.includes(k) || k === "lit" ? SPRINGS.quick : k === "ry" || k === "sink" ? SPRINGS.drop : springOf(k));
    if (folded) for (const k of ["hx", "rx", "size", "fan"]) b.figure[k].to = b.figure[k].next = b.figure[k].x;
    b.figure.blink.to = b.figure.blink.next = lids;
    b.figure.wide.to = b.figure.wide.next = open;
    b.eyes = eyes;
}

/** @param {Body} b @param {number} side */
export function turn(b, side) {
    if (!b.out || b.act || b.turned || b.pose !== "rest") return false;
    const way = (side < 0 ? -1 : 1) * b.flip;
    wear(b, "look");
    if (way > 0) for (const k of ["turn", "tilt"]) b.figure[k].to = b.figure[k].next = -(k === "turn" ? POSES.look.turn : POSES.look.tilt);
    b.eyes = "look";
    b.figure.blink.v += 95;
    flick(b);
    b.turned = true;
    return true;
}

/** @param {Body} b @param {number} force */
export function gust(b, force) {
    if (!b.out || !Number.isFinite(force) || Math.abs(force) < 0.2) return;
    b.gale += clamp(force, -14, 14);
    b.still = false;
}

/**
 * What a passing pointer pushes with: its speed, less the further from the
 * figure it went. Two looks on either side of it mean it went right by.
 * @param {number} vx @param {number} was @param {number} dx @param {number} dy @param {number} reach
 */
export function breeze(vx, was, dx, dy, reach) {
    const near = Math.hypot(was * dx < 0 ? 0 : dx, dy);
    return near < reach ? vx / 80 * (1 - near / reach) : 0;
}

/** @param {Sprung} s @param {number} h */
function pull(s, h) {
    if (s.wait > 0) { s.wait -= h; if (s.wait <= 0) s.to = s.next; }
    s.v += (-s.give[0] * (s.x - s.to) - s.give[1] * s.v) * h;
    s.x += s.v * h;
}

/** @param {{ x: number, v: number }} s @param {number[]} give @param {number} to @param {number} h */
function chase(s, give, to, h) {
    s.v += (give[0] * (to - s.x) - give[1] * s.v) * h;
    s.x += s.v * h;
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
        while (b.act && b.beat + 1 < SCORE.length && b.clock >= SCORE[b.beat + 1].at) strike(b, SCORE[++b.beat].pose);
        for (const k of KEYS) pull(b.figure[k], h);
        b.gale += (-AIR[0] * b.air - AIR[1] * b.gale - wind) * h;
        b.air += b.gale * h;
        if (Math.abs(b.air) > SWAY_MAX) { b.air = Math.sign(b.air) * SWAY_MAX; b.gale = 0; }
        chase(b.nod, NOD, b.air, h);
        chase(b.trail, TRAIL, b.nod.x, h);
    }
    if (settled(b, wind)) rest(b); else b.still = false;
    return b;
}

/** @param {Body} b */
export function finished(b) { return b.act === "finish" && b.clock >= FINISH_S; }
/** @param {Body} b */
export function gone(b) { return !b.out && b.figure.ry.x + b.figure.long.x < -6 && b.figure.hy.x < -32; }

/** @param {Body} b @param {number} wind */
function settled(b, wind) { return !b.act && Math.abs(wind) <= 0.5 && poised(b); }
/** @param {Body} b */
export function poised(b) {
    if ([[b.air, b.gale], [b.nod.x, b.nod.v], [b.trail.x, b.trail.v]].some(([x, v]) => Math.abs(x) > SWING_AT || Math.abs(v) > SWING_AT * 16)) return false;
    return KEYS.every(k => { const s = b.figure[k], e = near(k); return !(s.wait > 0) && Math.abs(s.x - s.to) < e && Math.abs(s.v) < e * 30; });
}

/** @param {Body} b */
export function rest(b) {
    b.act = "";
    b.air = b.gale = b.nod.x = b.nod.v = b.trail.x = b.trail.v = 0;
    for (const k of KEYS) { const s = b.figure[k]; s.x = s.to = s.next; s.v = 0; s.wait = 0; }
    b.still = true;
    return b;
}

/** @param {string} pose @param {string} act @param {number} side @param {number} toward @param {number} at @param {boolean} [leaving] @param {number} [lean] */
export function posed(pose, act, side, toward, at, leaving = false, lean = 0) {
    const b = create();
    if (lean) hello(b, lean); else come(b, pose, act, side, toward);
    if (leaving) { rest(b); leave(b); }
    for (let t = 0; t < at; t += 0.02) step(b, Math.min(0.02, at - t));
    return b;
}

const CHEEK = 15, WHIP = [0, 0.4, 0.9, 1.5, 2.2, 2.8];
/** @param {number} x @param {number} y @param {number} deg @returns {[number, number]} */
function hang(x, y, deg) {
    const c = Math.cos(deg * Math.PI / 180), s = Math.sin(deg * Math.PI / 180);
    return [x * c - y * s, x * s + y * c];
}
/** @param {Body} b @returns {Figure} */
export function figureOf(b) {
    /** @type {Record<string, number>} */
    const f = { flip: b.flip };
    for (const k of KEYS) f[k] = b.figure[k].x;
    const turn = -SWING_DEG * b.flip, sway = b.air * turn, nod = b.nod.x * turn, late = (b.trail.x - b.air) * turn;
    f.sway = sway;
    [f.hx, f.hy] = hang(f.hx, f.hy + CHEEK, nod);
    f.hy -= CHEEK;
    f.tilt += nod;
    [f.rx, f.ry] = hang(f.rx, f.ry, sway);
    WHIP.forEach((w, i) => { f["a" + i] += sway + late * w; });
    f.earL += (b.nod.x - b.air) * turn;
    f.earR += (b.nod.x - b.air) * turn;
    f.blink = clamp(f.blink, 0, 1);
    f.lit = clamp(f.lit, 0, 1);
    return /** @type {Figure} */ (/** @type {unknown} */ (f));
}
/** @param {Body} b */
export function moodOf(b) { return MOODS[b.eyes]; }

/** @type {Record<string, { small: number, big: number, most: number, apart: number, smallApart: number }>} */
const TEMPER = {
    quiet: { small: 600, big: 600, most: 3, apart: 45 * 60000, smallApart: 10 * 60000 },
    lively: { small: 60, big: 300, most: 5, apart: 20 * 60000, smallApart: 120000 }
};
const HOLD = { needs: 5000, done: 1400 };
const SAID_FOR = 10 * 60000;

/** @param {Record<string, number>} all @param {(v: number) => boolean} keep */
function only(all, keep) {
    /** @type {Record<string, number>} */
    const kept = {};
    for (const k of Object.keys(all)) if (keep(all[k])) kept[k] = all[k];
    return kept;
}

/** @returns {Memory} */
export function blank() { return { day: "", finishes: [], visitAt: 0, said: {} }; }

/** @param {string} text @returns {Memory} */
export function recall(text) {
    try {
        const o = JSON.parse(text);
        if (!o || typeof o !== "object") return blank();
        const said = o.said && typeof o.said === "object" && !Array.isArray(o.said) ? o.said : {};
        return {
            day: String(o.day || ""), visitAt: Number(o.visitAt) || 0,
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
        return { cue: { pose: "rest", act: "", hold: 0, rank: 1, lean: news.side && news.side > 0 ? -1 : 1 }, memory, why: "" };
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

export const HELLO = 0.7;
const ASIDE = 0.21;
/** @param {number} left @param {number} width @param {number} lean */
export function hangX(left, width, lean) { return left + width * (0.5 + ASIDE * lean); }

const LEAST = 28;
/** @param {number} edge @param {number} unit */
export function besideX(edge, unit) { return edge + SPAN * unit / 2; }

/** @param {Box} a @param {Box} b */
function meets(a, b) { return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h; }

/** @param {number} stripH */
export function stripUnit(stripH) { return stripH / TALL; }

/**
 * @param {{ lip: number, mid: number, edge: number, wide: number, high: number, stripH: number, unit: number, windows: Box[] | null }} o
 * @returns {string}
 */
export function seat(o) {
    const w = SPAN * o.unit, small = stripUnit(o.stripH);
    const under = { x: o.mid - w / 2, y: o.lip, w, h: TALL * o.unit };
    if (o.windows && under.y + under.h <= o.high && !o.windows.some(b => meets(b, under))) return "under";
    return small * TALL >= LEAST && besideX(o.edge, small) + SPAN * small / 2 <= o.wide ? "strip" : "";
}
