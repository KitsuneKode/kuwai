// @ts-check
import { POSES, SPAN, TALL, clamp } from "./mayuShape.mjs";

/** @typedef {import("./mayuShape.mjs").Figure} Figure */
/** @typedef {{ x: number, v: number, to: number }} Sprung */
/** @typedef {{ day: string, hoverDay: string, finishes: number[], visitAt: number, said: Record<string, number> }} Memory */
/** @typedef {{ kind: string, key?: string, seconds?: number, failed?: boolean }} Happening */
/** @typedef {{ pose: string, act: string, hold: number, rank: number }} Cue */
/** @typedef {{ x: number, y: number, w: number, h: number }} Box */

export const THREAD = 26;
export const STRIP_THREAD = 3;
export const GATHER_S = 0.24;
export const FINISH_S = 1.02;
const COIL_S = 0.12;
const SHRUG_S = 0.4;
export const UNIT = 0.42;

/** @param {number} t @returns {{ reach: number, alpha: number }} */
export function lipLight(t) {
    if (!(t >= 0 && t < 0.5)) return { reach: 0, alpha: 0 };
    return { reach: 1 - Math.exp(-t * 11), alpha: clamp(1 - t / 0.5, 0, 1) ** 1.5 };
}

const FIGURE = /** @type {(keyof Figure)[]} */ (["lift", "ant", "eye", "lid", "pupil", "smile", "look", "up", "tilt"]);
/** @type {Record<string, [number, number]>} */
const GIVE = { lift: [430, 28], ant: [520, 21], eye: [900, 46], lid: [1300, 60], pupil: [900, 50], smile: [1300, 72], look: [420, 36], up: [420, 36], tilt: [260, 20] };
/** @type {Record<string, number>} */
const REST = { lift: 0.08, ant: 0.004, eye: 0.004, lid: 0.004, pupil: 0.004, smile: 0.01, look: 0.01, up: 0.01, tilt: 0.05 };
const HANG = 210, AIR = 4.9, SWING_MAX = 0.62;

export function hidden() { return -TALL - 2; }

/** @param {number} [thread] */
export function create(thread = THREAD) {
    /** @type {Record<string, Sprung>} */
    const figure = {};
    for (const k of FIGURE) figure[k] = { x: POSES.sleep[k], v: 0, to: POSES.sleep[k] };
    return {
        thread, pose: "sleep", tone: "ink", out: false,
        len: { x: hidden(), v: 0, to: hidden() }, angle: 0, spin: 0, sweep: -9, level: 0,
        figure, act: "", clock: 0, struck: -1, shrugged: false, burst: -9, lively: false, life: 0, still: true
    };
}
/** @typedef {ReturnType<typeof create>} Body */

/** @param {Body} b @param {string} pose */
export function wear(b, pose) {
    const p = POSES[pose] || POSES.rest;
    if (b.pose !== pose) b.life = 0;
    b.pose = POSES[pose] ? pose : "rest";
    b.tone = p.tone;
    for (const k of FIGURE) b.figure[k].to = p[k];
    b.still = false;
}

/** @param {Body} b @param {string} pose @param {string} act @param {number} kick */
export function come(b, pose, act, kick) {
    if (!b.out) b.spin += clamp(kick, -9, 9);
    b.out = true;
    b.len.to = b.thread;
    b.act = "";
    wear(b, pose);
    if (act === "finish") { b.act = "finish"; b.clock = 0; b.struck = -1; b.shrugged = false; wear(b, "sleep"); b.tone = POSES.done.tone; }
}

/** @param {Body} b */
export function leave(b) {
    b.out = false;
    b.act = "";
    b.len.to = hidden();
    b.still = false;
    b.figure.lift.to = 6;
    b.figure.ant.to = -0.25;
    if (b.figure.lid.to > 0.6) b.figure.lid.to = 0.6;
}

/** @param {Body} b @param {number} force */
export function gust(b, force) {
    if (!b.out || !Number.isFinite(force) || Math.abs(force) < 0.2) return;
    b.spin += clamp(force, -5, 5);
    b.still = false;
}

/** @param {Body} b @param {number} x @param {number} y */
export function glance(b, x, y) {
    if (!b.out || b.act || b.pose === "think") return;
    const to = [clamp(x, -1, 1), clamp(y, -1, 1)];
    if (Math.abs(to[0] - b.figure.look.to) < 0.12 && Math.abs(to[1] - b.figure.up.to) < 0.12) return;
    b.figure.look.to = to[0];
    b.figure.up.to = to[1];
    b.still = false;
}

/** @param {Sprung} s @param {number} k @param {number} c @param {number} h */
function pull(s, k, c, h) {
    s.v += (-k * (s.x - s.to) - c * s.v) * h;
    s.x += s.v * h;
}

/** @param {Body} b */
function strike(b) {
    wear(b, "done");
    b.struck = b.clock;
    b.figure.lift.v += 900;
    b.figure.ant.v += 14;
    b.len.v += 330;
    b.spin += b.spin < 0 ? -2.2 : 2.2;
}

/**
 * @param {Body} b
 * @param {number} dt
 * @param {{ push?: number }} [world]
 */
export function step(b, dt, world) {
    let left = clamp(Number.isFinite(dt) ? dt : 0, 0, 0.1);
    const push = clamp(world && Number.isFinite(world.push) ? Number(world.push) : 0, -160, 160);
    while (left > 1e-6) {
        const h = Math.min(left, 0.004);
        left -= h;
        b.clock += h;
        b.life += h;
        if (b.act === "finish") {
            b.len.to = b.struck < 0 && b.clock > COIL_S ? b.thread - 15 : b.thread;
            if (b.struck < 0 && b.clock >= GATHER_S && b.len.x > b.thread - 24) strike(b);
            if (!b.shrugged && b.struck >= 0 && b.clock - b.struck > SHRUG_S) { b.shrugged = true; b.figure.lift.v -= 420; b.figure.ant.v += 9; }
        }
        pull(b.len, b.out ? 760 : 1000, b.out ? 37 : 60, h);
        const billow = b.out && !(b.act && b.struck < 0) ? clamp(b.len.v * 0.045, -8, 26) : 0;
        for (const k of FIGURE) {
            const s = b.figure[k], [stiff, damp] = GIVE[k], to = s.to;
            if (k === "lift") s.to = Math.max(0, to + billow + alive(b, "lift"));
            else if (k === "ant" || k === "look") s.to = to + alive(b, k);
            pull(s, stiff, damp, h);
            s.to = to;
        }
        if (b.figure.lift.x < 0) { b.figure.lift.x = 0; b.figure.lift.v = Math.max(0, b.figure.lift.v); }
        b.spin += (-HANG * Math.sin(b.angle) - AIR * b.spin - push * Math.cos(b.angle)) * h;
        b.angle += b.spin * h;
        if (Math.abs(b.angle) > SWING_MAX) { b.angle = Math.sign(b.angle) * SWING_MAX; b.spin *= -0.2; }
    }
    b.sweep = sweepOf(b);
    b.burst = b.struck >= 0 && b.clock - b.struck < 0.45 ? -0.7 + (b.clock - b.struck) * 11 : -9;
    b.still = settled(b, push);
    if (b.still) rest(b);
    return b;
}

/** @param {Body} b @param {string} k */
function alive(b, k) {
    if (!b.lively || !b.out) return 0;
    if (b.pose === "listen") return k === "ant" ? b.level * 0.35 : k === "lift" ? b.level * 10 : 0;
    if (b.pose === "think") return k === "look" ? Math.cos(b.life * 2.6) * 0.9 - 0.9 : 0;
    if (b.pose === "speak") return k === "lift" ? Math.sin(b.life * 21) * 5 * (0.55 + 0.45 * Math.sin(b.life * 6.7)) : 0;
    return 0;
}

/** @param {Body} b */
function sweepOf(b) {
    if (b.lively && b.out && (b.pose === "think" || b.pose === "work")) return -1.6 + (b.life * 5.2) % 12;
    return POSES[b.pose].sweep;
}

/** @param {Body} b */
export function finished(b) { return b.act === "finish" && b.clock >= FINISH_S; }
/** @param {Body} b */
export function gone(b) { return !b.out && b.len.x <= hidden() + 1.5; }
/** @param {Body} b */
export function struckFor(b) { return b.struck < 0 ? -1 : b.clock - b.struck; }

/** @param {Body} b @param {number} push */
function settled(b, push) {
    if (b.act || Math.abs(push) > 0.5) return false;
    if (b.struck >= 0 && b.clock - b.struck < 0.66) return false;
    if (b.lively && b.out && (b.pose === "think" || b.pose === "speak" || b.pose === "work" || (b.pose === "listen" && b.level > 0.02))) return false;
    if (Math.abs(b.len.x - b.len.to) > 0.1 || Math.abs(b.len.v) > 2) return false;
    if (Math.abs(b.angle) > 0.004 || Math.abs(b.spin) > 0.06) return false;
    return FIGURE.every(k => Math.abs(b.figure[k].x - b.figure[k].to) <= REST[k] && Math.abs(b.figure[k].v) <= REST[k] * 25);
}

/** @param {Body} b */
export function rest(b) {
    b.len.x = b.len.to; b.len.v = 0;
    b.angle = 0; b.spin = 0;
    for (const k of FIGURE) { b.figure[k].x = b.figure[k].to; b.figure[k].v = 0; }
    b.sweep = POSES[b.pose].sweep;
    b.burst = -9;
    b.still = true;
    return b;
}

/** @param {Body} b @returns {Figure} */
export function figureOf(b) {
    const f = b.figure;
    return { lift: f.lift.x, ant: f.ant.x, eye: f.eye.x, lid: f.lid.x, pupil: f.pupil.x, smile: f.smile.x, look: f.look.x, up: f.up.x, tilt: f.tilt.x, sweep: b.sweep, burst: b.burst };
}
/** @param {Figure} a @param {Figure} b */
export function alike(a, b) {
    return Math.abs(a.lift - b.lift) < 0.12 && Math.abs(a.sweep - b.sweep) < 0.02 && Math.abs(a.burst - b.burst) < 0.02
        && FIGURE.every(k => k === "lift" || Math.abs(a[k] - b[k]) < 0.012);
}
/** @param {Body} b */
export function swayOf(b) { return clamp(b.spin * 1.4, -9, 9); }

/** @type {Record<string, { small: number, big: number, most: number, apart: number, smallApart: number }>} */
const TEMPER = {
    quiet: { small: Infinity, big: 600, most: 3, apart: 45 * 60000, smallApart: Infinity },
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
    return ["sharing", "recording", "film", "away", "muted", "panel", "card", "take"].find(k => c[k]) || "";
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
        if (took >= temper.big && m.finishes.length < temper.most && now - last >= temper.apart)
            return { cue: { pose: "done", act: "finish", hold: 0, rank: 2 }, memory: Object.assign({}, m, { finishes: m.finishes.concat([now]), visitAt: now }), why: "" };
        if (took >= temper.small && now - m.visitAt >= temper.smallApart)
            return { cue: { pose: "done", act: "", hold: HOLD.done, rank: 2 }, memory: Object.assign({}, m, { visitAt: now }), why: "" };
        return no(took < Math.min(temper.small, temper.big) ? "short" : "enough");
    }
    return no("unknown");
}

/** @param {string} phase @param {boolean} speaking @returns {Cue | null} */
export function voice(phase, speaking) {
    const pose = phase === "do-listening" ? "listen" : phase === "do-working" ? "think" : phase === "do-ask" ? "needs" : speaking ? "speak" : "";
    return pose ? { pose, act: "", hold: 0, rank: 4 } : null;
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

/** @param {number} mid @param {number} half @param {number} unit */
export function hangX(mid, half, unit) { return mid + clamp(half * 0.42, 0, Math.max(0, half - SPAN * unit * 0.42)); }
/** @param {number} edge @param {number} unit */
export function besideX(edge, unit) { return edge + SPAN * unit / 2 + 6; }

/** @param {Box} a @param {Box} b */
function meets(a, b) { return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h; }

/**
 * @param {{ lip: number, mid: number, half: number, edge: number, wide: number, stripH: number, strip: boolean, unit: number, windows: Box[] | null }} o
 * @returns {string}
 */
export function seat(o) {
    const w = SPAN * o.unit, x = hangX(o.mid, o.half, o.unit);
    const under = { x: x - w / 2, y: o.lip, w, h: (THREAD + TALL + 6) * o.unit };
    if (o.windows && !o.windows.some(b => meets(b, under))) return "under";
    const fits = (STRIP_THREAD + TALL) * o.unit <= o.stripH && besideX(o.edge, o.unit) + w / 2 <= o.wide;
    return o.strip && fits ? "strip" : "";
}
