// @ts-check
import { KEYS, MOODS, POSES, REACTION_POSES, SPAN, TALL, clamp } from "./companionShape.mjs";

/** @typedef {import("./companionShape.mjs").Figure} Figure */
/** @typedef {import("./companionShape.mjs").Mood} Mood */
/** @typedef {{ x: number, v: number, to: number, next: number, wait: number, give: number[] }} Sprung */
/** @typedef {{ day: string, nightDay: string, finishes: number[], visitAt: number, said: Record<string, number>, lastLowAt: number }} Memory */
/** @typedef {{ kind: string, key?: string, seconds?: number, failed?: boolean, verified?: boolean, level?: number, critical?: boolean, side?: number }} Happening */
/** @typedef {{ reaction: string, pose: string, act: string, hold: number, rank: number, level?: number, critical?: boolean, impulse?: number }} Cue */
/** @typedef {{ x: number, y: number, w: number, h: number }} Box */
/** @typedef {{ id: string, category: string, label: string, pose: string, hold: number, rank: number, act: string, impulse: number }} ReactionSpec */

export const SILENT_DEFAULT = true;
export const LONG_IDLE_S = 120;
export const MAX_POSE_S = 6;
export const SPRINGS = { drop: [1069, 57.5], quick: [3329, 115] };
export const HIT_S = 0.46;
export const FOLD_S = 1.02;
export const FINISH_S = 1.85;
export const SCORE = [{ at: 0, pose: "coil" }, { at: 0.32, pose: "crouch" }, { at: HIT_S, pose: "agent_milestone" }, { at: FOLD_S, pose: "agent_done" }];
const BURST = [3000, 66], SWEEP = [[900, 48], [820, 44], [700, 38], [600, 32], [520, 27], [460, 23]], FALL = [760, 47];
const TAIL = ["rx", "ry", "long", "a0", "a1", "a2", "a3", "a4", "a5", "sink", "hip", "lit"];
const FANS = ["o1", "o2", "o3", "o4"];
const BODY_AFTER = 0.05, HEAD_AFTER = 0.11, CURL_AFTER = 0.05, TAIL_AFTER = 0.06, SIGN_AFTER = 0.13, WAVE = 0.022;
const AIR = [320, 13.0], NOD = [1200, 48], TRAIL = [620, 34], SWAY_MAX = 1, REST_AT = 0.01, SWING_AT = 0.016;
export const SWING_DEG = 12;
const ANGLES = ["tilt", "earL", "earR", "a0", "a1", "a2", "a3", "a4", "a5"], LENGTHS = ["hx", "hy", "rx", "ry", "long", "sink"];

/** @type {ReactionSpec[]} */
export const REACTIONS = [
    { id: "agent_waiting", category: "agents", label: "Agent waiting", pose: "agent_waiting", hold: 4800, rank: 4, act: "", impulse: 2.4 },
    { id: "agent_done", category: "agents", label: "Agent finished", pose: "agent_done", hold: 2000, rank: 3, act: "", impulse: 1.8 },
    { id: "agent_milestone", category: "agents", label: "Verified finish", pose: "agent_milestone", hold: 0, rank: 3, act: "finish", impulse: 0 },
    { id: "agent_failed", category: "agents", label: "Agent failed", pose: "agent_failed", hold: 3200, rank: 4, act: "", impulse: 9.2 },
    { id: "all_quiet", category: "agents", label: "All quiet", pose: "all_quiet", hold: 2400, rank: 2, act: "", impulse: 1.0 },
    { id: "volume_up", category: "audio", label: "Volume up", pose: "volume_up", hold: 1500, rank: 2, act: "", impulse: 3.4 },
    { id: "volume_down", category: "audio", label: "Volume down", pose: "volume_down", hold: 1500, rank: 2, act: "", impulse: -2.0 },
    { id: "volume_muted", category: "audio", label: "Muted", pose: "volume_muted", hold: 1800, rank: 2, act: "", impulse: 4.5 },
    { id: "battery_low", category: "power", label: "Battery low", pose: "battery_low", hold: 3600, rank: 3, act: "", impulse: -1.6 },
    { id: "battery_plugged", category: "power", label: "Charger connected", pose: "battery_plugged", hold: 2400, rank: 3, act: "", impulse: 5.0 },
    { id: "long_idle", category: "presence", label: "Long idle", pose: "long_idle", hold: 0, rank: 1, act: "", impulse: 0.8 },
    { id: "late_night", category: "presence", label: "Late night", pose: "late_night", hold: 3200, rank: 1, act: "", impulse: 1.2 }
];

export const REACTION_IDS = /** @type {string[]} */ (Array.from(REACTION_POSES));

/** @type {Record<string, ReactionSpec>} */
export const BY_ID = {};
for (const r of REACTIONS) BY_ID[r.id] = r;

/** @param {string} k */
function near(k) { return ANGLES.includes(k) ? 0.3 : LENGTHS.includes(k) ? 0.06 : REST_AT; }

/** @param {string} k */
function springOf(k) {
    if (/^a\d$/.test(k)) return SWEEP[Number(k[1])];
    if (k === "ry" || k === "sink") return FALL;
    return ["blink", "wide", "lit", "tilt", "mouth", "signShow", "level"].includes(k) ? SPRINGS.quick : SPRINGS.drop;
}

export function create() {
    /** @type {Record<string, Sprung>} */
    const figure = {};
    for (const k of KEYS) figure[k] = { x: POSES.gone[k], v: 0, to: POSES.gone[k], next: POSES.gone[k], wait: 0, give: springOf(k) };
    return { pose: "gone", eyes: "gone", critical: false, out: false, flip: 1, air: 0, gale: 0, nod: { x: 0, v: 0 }, trail: { x: 0, v: 0 }, figure, act: "", clock: 0, beat: 0, still: true };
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
    if (pose === "agent_milestone") wear(b, pose, k => FANS.includes(k) ? (FANS.indexOf(k) + 1) * WAVE : k === "signShow" ? WAVE * 3 : 0, k => k === "blink" ? SPRINGS.quick : BURST);
    else if (pose === "agent_done") wear(b, pose, k => FANS.includes(k) ? (3 - FANS.indexOf(k)) * WAVE : k === "long" ? WAVE * 9 : TAIL.includes(k) || k === "fan" ? WAVE * 6 : k === "blink" ? 0 : WAVE * 3, k => FANS.includes(k) ? SPRINGS.quick : springOf(k));
    else wear(b, pose);
}

/** @param {Body} b */
function flick(b) { b.figure.earR.v += 520; }

/**
 * @param {Body} b
 * @param {Cue} cue
 * @param {{ side?: number, toward?: number, still?: boolean }} [opts]
 */
export function come(b, cue, opts = {}) {
    const spec = BY_ID[cue.reaction] || null;
    const pose = spec ? spec.pose : (POSES[cue.pose] ? cue.pose : "rest");
    const side = opts.side || -1;
    const toward = opts.toward || 0;
    const fresh = !b.out && b.figure.ry.x < -20;
    if (!b.out && fresh) b.flip = toward || (side < 0 ? 1 : -1);
    b.out = true;
    b.critical = cue.critical === true;
    b.act = !opts.still && cue.act === "finish" ? "finish" : "";
    b.clock = 0;
    b.beat = 0;
    const first = b.act ? "coil" : pose;
    wear(b, first, k => !fresh ? (k === "signShow" ? 0.04 : 0)
        : k === "signShow" ? SIGN_AFTER
        : !TAIL.includes(k) ? HEAD_AFTER
        : k === "sink" ? BODY_AFTER
        : k === "long" ? CURL_AFTER * 2
        : /^a\d$/.test(k) && ["agent_waiting", "agent_done", "long_idle"].includes(first) ? CURL_AFTER : 0);
    b.eyes = first;
    if (typeof cue.level === "number" && Number.isFinite(cue.level)) {
        const lv = clamp(cue.level, 0, 1);
        b.figure.level.to = b.figure.level.next = lv;
        if (pose === "volume_up") b.figure.lit.to = b.figure.lit.next = 0.48 + 0.52 * lv;
    }
    if (first === "agent_waiting" && toward && toward !== b.flip) {
        b.figure.a4.to = b.figure.a4.next = -100;
        b.figure.a5.to = b.figure.a5.next = -150;
    }
    if (fresh) for (const k of ["hx", "size", "rx", "fan", "level"]) {
        b.figure[k].x = b.figure[k].to = b.figure[k].next;
        b.figure[k].v = 0;
    }
    if (!b.act && !["agent_done", "long_idle", "all_quiet", "battery_low"].includes(first)) flick(b);
    const imp = typeof cue.impulse === "number" ? cue.impulse : (spec ? spec.impulse : 0);
    if (!b.act && imp) b.gale += clamp(imp * b.flip, -12, 12);
}

/** @param {Body} b */
export function leave(b) {
    const eyes = b.eyes, lids = b.figure.blink.next, open = b.figure.wide.next;
    b.act = "";
    b.out = false;
    const folded = FANS.every(k => b.figure[k].x < 0.1), late = Math.abs(b.figure.a4.x - 90) > 60 ? TAIL_AFTER * 2 : TAIL_AFTER;
    wear(b, "gone", k => k === "ry" ? late : k === "lit" ? late + 0.02 : k === "sink" ? folded ? TAIL_AFTER / 2 : late : 0,
        k => FANS.includes(k) || k === "lit" || k === "signShow" || k === "mouth" ? SPRINGS.quick : k === "ry" || k === "sink" ? SPRINGS.drop : springOf(k));
    if (folded) for (const k of ["hx", "rx", "size", "fan", "level"]) b.figure[k].to = b.figure[k].next = b.figure[k].x;
    b.figure.blink.to = b.figure.blink.next = lids;
    b.figure.wide.to = b.figure.wide.next = open;
    b.eyes = eyes;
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

/**
 * @param {string} reactionId
 * @param {number} at
 * @param {{ side?: number, toward?: number, leaving?: boolean, level?: number, critical?: boolean, still?: boolean }} [opts]
 */
export function posed(reactionId, at, opts = {}) {
    const spec = BY_ID[reactionId];
    const cue = spec
        ? { reaction: spec.id, pose: spec.pose, act: opts.still ? "" : spec.act, hold: spec.hold, rank: spec.rank, level: opts.level, critical: opts.critical, impulse: spec.impulse }
        : { reaction: "rest", pose: "rest", act: "", hold: 0, rank: 1 };
    const b = create();
    come(b, cue, { side: opts.side || -1, toward: opts.toward || 0, still: opts.still });
    if (opts.still) { rest(b); return b; }
    if (opts.leaving) { rest(b); leave(b); }
    const untilT = typeof at === "number" && Number.isFinite(at) ? clamp(at, 0, MAX_POSE_S) : 0;
    for (let t = 0; t < untilT; t += 0.02) step(b, Math.min(0.02, untilT - t));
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
    f.mouth = clamp(f.mouth, 0, 1);
    f.signShow = clamp(f.signShow, 0, 1);
    f.level = clamp(f.level, 0, 1);
    return /** @type {Figure} */ (/** @type {unknown} */ (f));
}

/** @param {Body} b @returns {Mood} */
export function moodOf(b) {
    const base = MOODS[b.eyes] || MOODS.rest;
    if (b.eyes === "battery_low" && b.critical) return Object.assign({}, base, { tone: "failed", accent2: "failed" });
    return base;
}

const SAID_FOR = 5 * 60000;
const MILESTONE_MIN_S = 180;
const MILESTONE_APART_MS = 20 * 60000;
const MILESTONE_MAX_DAY = 5;
const LOW_BAT_COOLDOWN_MS = 10 * 60000;

/** @param {Record<string, number>} all @param {(v: number) => boolean} keep */
function only(all, keep) {
    /** @type {Record<string, number>} */
    const kept = {};
    for (const k of Object.keys(all)) if (keep(all[k])) kept[k] = all[k];
    return kept;
}

/** @returns {Memory} */
export function blank() { return { day: "", nightDay: "", finishes: [], visitAt: 0, said: {}, lastLowAt: 0 }; }

/** @param {string} text @returns {Memory} */
export function recall(text) {
    try {
        const o = JSON.parse(text);
        if (!o || typeof o !== "object" || Array.isArray(o)) return blank();
        const said = o.said && typeof o.said === "object" && !Array.isArray(o.said) ? o.said : {};
        return {
            day: String(o.day || ""),
            nightDay: String(o.nightDay || ""),
            visitAt: Number(o.visitAt) || 0,
            lastLowAt: Number(o.lastLowAt) || 0,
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

/** @param {number} now @param {string} [sleepAt] */
export function nightCheck(now, sleepAt) {
    const d = new Date(now);
    const mins = d.getHours() * 60 + d.getMinutes();
    const parts = String(sleepAt || "23:00").split(":");
    const startH = Number(parts[0]), startM = Number(parts[1]);
    const rawStart = Number.isFinite(startH) && Number.isFinite(startM) && startH >= 0 && startH < 24 && startM >= 0 && startM < 60
        ? startH * 60 + startM : 23 * 60;
    const at = rawStart <= 300 ? Math.min(rawStart, 23 * 60) : Math.min(rawStart, 23 * 60 + 30);
    const late = rawStart <= 300 ? (mins >= rawStart && mins < 300) || mins >= 23 * 60 : (mins >= at || mins < 300);
    const cycleDay = dayOf(now - 5 * 3600000);
    return { late, cycleDay };
}

/** @param {Record<string, boolean>} c @returns {string} */
export function blocked(c) {
    return ["sharing", "recording", "film", "away", "muted", "voice", "asking"].find(k => c[k]) || "";
}

/** @param {string} why */
export function atOnce(why) { return ["sharing", "recording", "film", "away", "asking"].includes(why); }

/** @param {Record<string, boolean>} c */
export function busy(c) {
    return !!(c.panelHere || c.notchMenuOpen || c.cardHere || c.grown || c.hoverCard
        || c.voxWords || c.voxSat || c.recSat || c.dropShelf || !c.outNow
        || c.authShowing || c.actConfirm);
}

/** @param {ReactionSpec} spec @param {Partial<Cue>} [extra] @returns {Cue} */
export function cueFor(spec, extra = {}) {
    return Object.assign({
        reaction: spec.id,
        pose: spec.pose,
        act: spec.act,
        hold: spec.hold,
        rank: spec.rank,
        impulse: spec.impulse
    }, extra);
}

/**
 * @param {boolean} enabled
 * @param {Memory} memory
 * @param {Happening} news
 * @param {string} barred
 * @param {number} now
 * @returns {{ cue: Cue | null, memory: Memory, why: string }}
 */
export function decide(enabled, memory, news, barred, now) {
    /** @param {string} why */
    const no = why => ({ cue: null, memory, why });
    if (!enabled) return no("off");
    if (barred) return no(barred);
    const today = dayOf(now);
    const m = Object.assign({}, memory, {
        day: today,
        finishes: memory.finishes.filter(t => dayOf(t) === today && t <= now),
        said: only(memory.said, t => now - t < SAID_FOR && t <= now)
    });
    const kind = news.kind;
    if (kind === "agent_waiting") {
        const key = "w:" + String(news.key || "");
        if (news.key && m.said[key]) return no("said");
        const nextSaid = news.key ? Object.assign({}, m.said, { [key]: now }) : m.said;
        return { cue: cueFor(BY_ID.agent_waiting), memory: Object.assign({}, m, { said: nextSaid, visitAt: now }), why: "" };
    }
    if (kind === "agent_failed") {
        const key = "f:" + String(news.key || "");
        if (news.key && m.said[key]) return no("said");
        const nextSaid = news.key ? Object.assign({}, m.said, { [key]: now }) : m.said;
        return { cue: cueFor(BY_ID.agent_failed), memory: Object.assign({}, m, { said: nextSaid, visitAt: now }), why: "" };
    }
    if (kind === "agent_done" || kind === "agent_milestone") {
        if (news.failed) return { cue: cueFor(BY_ID.agent_failed), memory: Object.assign({}, m, { visitAt: now }), why: "" };
        const took = Number(news.seconds) || 0;
        const last = m.finishes.length ? Math.max(...m.finishes) : -Infinity;
        if (kind === "agent_milestone" || (news.verified && took >= MILESTONE_MIN_S && m.finishes.length < MILESTONE_MAX_DAY && now - last >= MILESTONE_APART_MS)) {
            return { cue: cueFor(BY_ID.agent_milestone), memory: Object.assign({}, m, { finishes: m.finishes.concat([now]), visitAt: now }), why: "" };
        }
        return { cue: cueFor(BY_ID.agent_done), memory: Object.assign({}, m, { visitAt: now }), why: "" };
    }
    if (kind === "all_quiet") {
        return { cue: cueFor(BY_ID.all_quiet), memory: Object.assign({}, m, { visitAt: now }), why: "" };
    }
    if (kind === "volume_up" || kind === "volume_down" || kind === "volume_muted") {
        const spec = BY_ID[kind];
        return { cue: cueFor(spec, typeof news.level === "number" ? { level: clamp(news.level, 0, 1) } : {}), memory: m, why: "" };
    }
    if (kind === "battery_low") {
        if (!news.critical && m.lastLowAt && now - m.lastLowAt < LOW_BAT_COOLDOWN_MS) return no("cooldown");
        return { cue: cueFor(BY_ID.battery_low, { critical: news.critical === true }), memory: Object.assign({}, m, { lastLowAt: now, visitAt: now }), why: "" };
    }
    if (kind === "battery_plugged") {
        return { cue: cueFor(BY_ID.battery_plugged), memory: Object.assign({}, m, { lastLowAt: 0, visitAt: now }), why: "" };
    }
    if (kind === "long_idle") {
        return { cue: cueFor(BY_ID.long_idle), memory: m, why: "" };
    }
    if (kind === "late_night") {
        const cycle = news.key || nightCheck(now).cycleDay;
        if (m.nightDay === cycle) return no("said");
        return { cue: cueFor(BY_ID.late_night), memory: Object.assign({}, m, { nightDay: cycle, visitAt: now }), why: "" };
    }
    return no("unknown");
}

/** @param {Cue | null} showing @param {Cue} next */
export function takes(showing, next) { return !showing || next.rank >= showing.rank; }

/**
 * @param {{ seen: Record<string, { state: string, from: number }>, activeCount: number } | null} before
 * @param {{ key: string, state: string }[]} sessions
 * @param {number} now
 * @returns {{ state: { seen: Record<string, { state: string, from: number }>, activeCount: number }, news: Happening[] }}
 */
export function followAgents(before, sessions, now) {
    /** @type {Record<string, { state: string, from: number }>} */
    const seen = {};
    /** @type {Happening[]} */
    const news = [];
    let activeCount = 0, needCount = 0, errorCount = 0;
    for (const s of sessions || []) {
        if (!s || !s.key) continue;
        if (s.state === "working" || s.state === "needs") activeCount++;
        if (s.state === "needs") needCount++;
        if (s.state === "error") errorCount++;
        const was = before ? before.seen[s.key] : null;
        const from = was && (was.state === s.state || (was.state === "needs" && s.state === "working") || (was.state === "working" && s.state === "needs")) ? was.from : now;
        seen[s.key] = { state: s.state, from };
        if (!before) continue;
        if (!was) {
            if (s.state === "needs") news.push({ kind: "agent_waiting", key: s.key });
            else if (s.state === "error") news.push({ kind: "agent_failed", key: s.key });
            continue;
        }
        if (was.state === s.state) continue;
        if (s.state === "needs") news.push({ kind: "agent_waiting", key: s.key });
        else if (s.state === "error") news.push({ kind: "agent_failed", key: s.key });
        else if (s.state === "done" && (was.state === "working" || was.state === "needs")) {
            news.push({ kind: "agent_done", key: s.key, seconds: (now - was.from) / 1000 });
        }
    }
    if (before && before.activeCount > 0 && activeCount === 0 && needCount === 0 && errorCount === 0 && !news.some(n => n.kind === "agent_failed" || n.kind === "agent_waiting")) {
        news.push({ kind: "all_quiet" });
    }
    return { state: { seen, activeCount }, news };
}

const VOL_STEP = 0.008;

/**
 * @param {number} acLockS
 * @param {number} batLockS
 * @param {boolean} onBattery
 */
export function idleTimeout(acLockS, batLockS, onBattery) {
    const lock = Number(onBattery ? batLockS : acLockS) || 0;
    if (lock > 0) return Math.max(30, Math.min(LONG_IDLE_S, Math.floor(lock * 0.6)));
    return LONG_IDLE_S;
}

/**
 * @param {{ volume: number, muted: boolean } | null} before
 * @param {number} volume
 * @param {boolean} muted
 * @returns {{ state: { volume: number, muted: boolean }, news: Happening | null }}
 */
export function followVolume(before, volume, muted) {
    const v = clamp(Number.isFinite(volume) ? volume : 0, 0, 1);
    const m = !!muted;
    const state = { volume: v, muted: m };
    if (!before) return { state, news: null };
    if (m && !before.muted) return { state, news: { kind: "volume_muted", level: 0 } };
    if (!m && before.muted) return { state, news: { kind: v > 0 ? "volume_up" : "volume_muted", level: v } };
    if (m) return { state, news: null };
    if (v <= 0.005 && before.volume > 0.005) return { state, news: { kind: "volume_muted", level: 0 } };
    const delta = v - before.volume;
    if (delta >= VOL_STEP) return { state, news: { kind: "volume_up", level: v } };
    if (delta <= -VOL_STEP) return { state, news: { kind: "volume_down", level: v } };
    return { state: before, news: null };
}

/**
 * @param {{ kind: string, level: string } | null} before
 * @param {{ kind: string, level?: string, pct?: number }} info
 * @param {string} [plug]
 * @returns {{ state: { kind: string, level: string }, news: Happening | null }}
 */
export function followBattery(before, info, plug = "") {
    const kind = String((info && info.kind) || "none");
    const level = String((info && info.level) || "normal");
    const state = { kind, level };
    if (plug === "in") return { state, news: { kind: "battery_plugged" } };
    if (!before) return { state, news: null };
    if (kind === "charging" && before.kind === "battery") return { state, news: { kind: "battery_plugged" } };
    if (kind === "battery" && (level === "low" || level === "critical") && before.level !== level) {
        return { state, news: { kind: "battery_low", critical: level === "critical" } };
    }
    return { state, news: null };
}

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
