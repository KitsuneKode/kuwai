// @ts-check
import { agentFor } from "../../config/agentRegistry.mjs";

/** @param {number} index @param {number} length */
export function clampIndex(index, length) {
    if (!length || length <= 0) return 0;
    const n = Math.trunc(index || 0);
    return ((n % length) + length) % length;
}

/** @param {number} index @param {number} delta @param {number} length */
export function stepIndex(index, delta, length) {
    if (!length || length <= 1) return 0;
    const cur = clampIndex(index, length);
    return (((cur + Math.trunc(delta || 0)) % length) + length) % length;
}

/** @param {string | undefined} agent @param {string | undefined} fallback */
export function shortAgent(agent, fallback) {
    const known = agentFor(agent);
    if (known) return known.short;
    const raw = String(agent || "").trim().toLowerCase();
    if (raw) return raw.charAt(0).toUpperCase() + raw.slice(1, 10);
    return String(fallback || "Agent");
}

/** @param {number} sinceMs @param {number} nowMs */
export function formatWait(sinceMs, nowMs) {
    if (!sinceMs || !nowMs || sinceMs <= 0) return "";
    const diff = Math.max(0, nowMs - sinceMs);
    if (diff < 60000) return "just now";
    const mins = Math.floor(diff / 60000);
    if (mins < 60) return mins + "m";
    const h = Math.floor(mins / 60);
    const m = mins % 60;
    return m ? h + "h " + m + "m" : h + "h";
}

/** @param {string | undefined} s @param {number} max */
function trimText(s, max) {
    const clean = String(s || "").replace(/\s+/g, " ").trim();
    if (!clean) return "";
    return clean.length > max ? clean.slice(0, max - 1).trim() + "…" : clean;
}


const STATE_RANK = /** @type {Record<string, number>} */ ({
    needs: 0,
    error: 1,
    working: 2,
    done: 3
});

/**
 * @param {any} s
 * @returns {"needs" | "error" | "working" | "done" | ""}
 */
function sessionState(s) {
    if (!s) return "";
    const st = String(s.state || "");
    if (st === "needs" || s.needs) return "needs";
    if (st === "error" || s.failed) return "error";
    if (st === "working") return "working";
    if (st === "done") return "done";
    return "";
}

/**
 * Each provider once (Claude, Devin…, never Devin twice), with how many of its
 * sessions there are and its most urgent state: up to `max` of them, the most
 * used, with one that needs you always among them; ordered by state (needs
 * you first), then by use.
 * @param {{ agent: string, state: string, key: string }[]} items
 * @param {number} max
 * @returns {{ agent: string, state: string, key: string, count: number }[]}
 */
export function distinctMarks(items, max) {
    /** @type {Record<string, { agent: string, state: string, key: string, count: number, first: number }>} */
    const by = {};
    /** @type {{ agent: string, state: string, key: string, count: number, first: number }[]} */
    const list = [];
    (items || []).forEach((it, i) => {
        const k = String(it.agent || "agent").toLowerCase();
        let e = by[k];
        if (!e) list.push(e = by[k] = { agent: it.agent, state: it.state, key: k, count: 0, first: i });
        e.count++;
        if ((STATE_RANK[it.state] ?? 9) < (STATE_RANK[e.state] ?? 9)) e.state = it.state;
    });
    const rank = (/** @type {{ state: string }} */ e) => STATE_RANK[e.state] ?? 9;
    let pick = list.slice().sort((a, b) => (b.count - a.count) || (rank(a) - rank(b)) || (a.first - b.first)).slice(0, max);
    const asking = list.filter(e => e.state === "needs" && !pick.includes(e)).sort((a, b) => b.count - a.count || a.first - b.first)[0];
    if (asking && pick.length) pick = pick.slice(0, pick.length - 1).concat([asking]);
    return pick.sort((a, b) => (rank(a) - rank(b)) || (b.count - a.count) || (a.first - b.first))
        .map(e => ({ agent: e.agent, state: e.state, key: e.key, count: e.count }));
}

/**
 * @param {any[]} sessions
 * @param {number} [doneCount]
 * @param {boolean} [keepDone]
 */
export function agentStackSummary(sessions, doneCount, keepDone = false) {
    const raw = Array.isArray(sessions) ? sessions : [];
    let items = [];
    for (const s of raw) {
        const st = sessionState(s);
        if (!st) continue;
        items.push({
            key: String(s.key || ""),
            agent: String(s.agent || "agent"),
            state: st,
            title: String(s.title || ""),
            word: String(s.word || ""),
            t: Number(s.t || 0),
            raw: s
        });
    }
    if (!keepDone) {
        const recent = items.filter(x => x.state === "done").sort((a, b) => b.t - a.t).slice(0, Math.max(0, Math.trunc(doneCount || 0)));
        items = items.filter(x => x.state !== "done" || recent.includes(x));
    }
    items.sort((a, b) => (STATE_RANK[a.state] - STATE_RANK[b.state]) || ((a.t || Infinity) - (b.t || Infinity)));
    const needs = items.filter(x => x.state === "needs").length;
    const error = items.filter(x => x.state === "error").length;
    const working = items.filter(x => x.state === "working").length;
    const doneItems = items.filter(x => x.state === "done").length;
    const extraDone = Math.max(0, Math.trunc(doneCount || 0) - doneItems);
    const done = doneItems + extraDone;
    const total = items.length + extraDone;
    const status = needs > 0 ? "needs" : error > 0 ? "error" : working > 0 ? "working" : done > 0 ? "done" : "";

    const avatars = distinctMarks(items, 3);
    if (avatars.length === 0 && extraDone > 0) {
        avatars.push({ agent: "agent", state: "done", key: "done:0", count: extraDone });
    }
    return { avatars, total, status, needs, error, working, done, items };
}

/**
 * What waits for the person: asked, failed or finished. Work under way is left out.
 * @param {ReturnType<typeof agentStackSummary>} sum
 * @returns {ReturnType<typeof agentStackSummary>}
 */
export function waitingSummary(sum) {
    const items = sum.items.filter(x => x.state !== "working");
    const extraDone = Math.max(0, sum.done - items.filter(x => x.state === "done").length);
    const avatars = distinctMarks(items, 3);
    if (avatars.length === 0 && extraDone > 0) avatars.push({ agent: "agent", state: "done", key: "done:0", count: extraDone });
    const status = sum.needs > 0 ? "needs" : sum.error > 0 ? "error" : sum.done > 0 ? "done" : "";
    return { avatars, total: items.length + extraDone, status, needs: sum.needs, error: sum.error, working: 0, done: sum.done, items };
}

/**
 * Which pills may stand beside the clock when only what needs you shows there.
 * @param {Record<string, boolean>} demand
 * @param {{ updating: boolean, reviewRestart: boolean, chosenAwake: boolean, awakeNews: boolean }} facts
 * @returns {Record<string, boolean>}
 */
export function onlyNeeded(demand, facts) {
    return Object.assign({}, demand, {
        updates: !!demand.updates && (facts.updating || facts.reviewRestart),
        limits: false,
        caffeine: !!demand.caffeine && (facts.chosenAwake || facts.awakeNews),
    });
}

/**
 * @param {any[]} sessions
 * @param {number} nowMs
 * @param {number} [maxRows]
 */
export function agentFanRows(sessions, nowMs, maxRows) {
    const cap = Math.max(1, maxRows || 6);
    const sum = agentStackSummary(sessions, 0, true);
    const rows = sum.items.slice(0, cap).map(it => {
        const who = shortAgent(it.agent, "Agent");
        const rawTask = trimText(it.title, 26);
        const task = rawTask && rawTask.toLowerCase() !== who.toLowerCase() ? rawTask : "";
        const waited = it.state === "needs" ? formatWait(it.t, nowMs) : "";
        const stateLabel = it.state === "needs" ? (waited ? "Needs you · " + waited : "Needs you")
            : it.state === "error" ? "Failed"
            : it.state === "working" ? "Working"
            : "Done";
        return {
            key: it.key,
            agent: it.agent,
            who,
            task,
            state: it.state,
            stateLabel,
            raw: it.raw
        };
    });
    return { rows, more: Math.max(0, sum.items.length - cap) };
}


/**
 * @typedef {{ members: string[], front: string, index: number }} SlotStack
 * @typedef {{ sides: Record<string, number>, stacks: Record<string, SlotStack>, overflow: string[] }} SlotPlan
 */

/**
 * @param {string[]} keys  what's out, most urgent first
 * @param {Record<string, number>} preferred  each one's side: -1 left, 1 right
 * @param {number} leftSlots  how many capsules fit on the left
 * @param {number} rightSlots  and on the right
 * @param {number} perSide  the most either side shows
 * @param {Record<string, string>} [fronts]  per side ("-1", "0", "1"), the stack member in front
 * @param {boolean} [keepSides]
 * @param {string[]} [own]  what never takes turns: a slot of its own on its side while two fit there
 * @returns {SlotPlan}
 */
export function arrangeStacks(keys, preferred, leftSlots, rightSlots, perSide, fronts, keepSides = false, own = []) {
    const most = Math.max(0, Math.trunc(perSide || 0));
    /** @param {string} key */
    const home = key => (preferred && preferred[key]) === 1 ? 1 : -1;
    /** @type {Record<string, number>} */
    const room = { "-1": Math.max(0, Math.trunc(leftSlots || 0)), "1": Math.max(0, Math.trunc(rightSlots || 0)) };
    /** @type {Record<string, number>} */
    const cap = { "-1": most, "1": most };
    const wanted = Array.isArray(keys) ? keys : [];
    const alone = wanted.filter(key => {
        const side = home(key);
        if (own.indexOf(key) < 0 || room[side] < 2) return false;
        room[side]--;
        cap[side] = Math.max(1, cap[side] - 1);
        return true;
    });
    for (const side of [-1, 1]) cap[side] = Math.min(cap[side], room[side]);
    /** @type {Record<string, string[]>} */
    const lanes = { "-1": [], "1": [] };
    /** @type {Record<string, string[]>} */
    const spill = { "-1": [], "0": [], "1": [] };
    for (const key of wanted) {
        if (alone.indexOf(key) >= 0) continue;
        const pref = home(key);
        if (lanes[pref].length < cap[pref]) lanes[pref].push(key);
        else if ((!keepSides || !cap[pref]) && lanes[-pref].length < cap[-pref]) lanes[-pref].push(key);
        else spill[cap[pref] > 0 ? pref : cap[-pref] > 0 ? -pref : 0].push(key);
    }
    /** @type {Record<string, number>} */
    const sides = {};
    for (const key of alone) sides[key] = home(key);
    /** @type {Record<string, SlotStack>} */
    const stacks = {};
    /** @type {string[]} */
    const overflow = [];
    for (const side of [-1, 1]) {
        const members = spill[side].length ? [/** @type {string} */ (lanes[side].pop())].concat(spill[side]) : [];
        for (const k of lanes[side]) sides[k] = side;
        if (members.length) stacks[side] = stackFrom(members, fronts && fronts[side]);
    }
    if (spill[0].length) stacks[0] = stackFrom(spill[0], fronts && fronts[0]);
    for (const side of Object.keys(stacks)) {
        const st = stacks[side];
        sides[st.front] = Number(side);
        for (const k of st.members) if (k !== st.front) overflow.push(k);
    }
    return { sides, stacks, overflow };
}

/** @param {string[]} members @param {string | undefined} want @returns {SlotStack} */
function stackFrom(members, want) {
    const index = Math.max(0, want ? members.indexOf(want) : 0);
    return { members, front: members[index], index };
}

/** The stack (and its side) a capsule is in, or null. @param {SlotPlan} plan @param {string} key */
export function stackOf(plan, key) {
    const stacks = plan && plan.stacks ? plan.stacks : {};
    for (const side of Object.keys(stacks)) {
        const st = stacks[side];
        if (st.members.indexOf(key) >= 0) return { side: Number(side), members: st.members, front: st.front, index: st.index };
    }
    return null;
}

/** Who comes to the front next (wrapping). @param {string[]} members @param {string} front @param {number} delta */
export function nextFront(members, front, delta) {
    if (!Array.isArray(members) || !members.length) return "";
    const at = Math.max(0, members.indexOf(front));
    return members[stepIndex(at, delta >= 0 ? 1 : -1, members.length)];
}

export const STACK_ROUTINE_MS = 4500;
export const STACK_PRIORITY_MS = 9000;
/** @param {string} key @param {string[]} urgent */
export function stackDwell(key, urgent) {
    return Array.isArray(urgent) && urgent.indexOf(key) >= 0 ? STACK_PRIORITY_MS : STACK_ROUTINE_MS;
}

/**
 * The stack takes turns only while nobody's looking at it closely and the
 * screen is seen: not under the pointer, not with its card out, not locked,
 * off or under the saver, and never with reduced motion.
 * @param {{ on: boolean, atRest: boolean, hovered: boolean, card: boolean, locked: boolean, off: boolean, saver: boolean, reduceMotion: boolean, rehearsing?: boolean }} p
 */
export function stackTurns(p) {
    return !!p.on && !!p.atRest && !p.hovered && !p.card && !p.locked && !p.off && !p.saver && !p.reduceMotion && !p.rehearsing;
}

/**
 * The music capsule's edge, from its album art: a cool glass tint, never a
 * white ring. Bright art is pulled further toward the glass and its alpha
 * capped (0.32 down to 0.26); the halo stays off (music isn't asking).
 * @param {number} r @param {number} g @param {number} b  0..1
 * @returns {{ r: number, g: number, b: number, a: number }}
 */
export function calmTone(r, g, b) {
    const c = [r, g, b].map(v => Math.max(0, Math.min(1, Number(v) || 0)));
    const lum = 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
    const bright = Math.max(0, Math.min(1, (lum - 0.5) / 0.5));
    const glass = [0.56, 0.62, 0.72];
    const t = 0.35 + 0.4 * bright;
    const mixed = c.map((v, i) => v + (glass[i] - v) * t);
    const top = Math.max(mixed[0], mixed[1], mixed[2]);
    const k = top > 0.8 ? 0.8 / top : 1;
    return { r: mixed[0] * k, g: mixed[1] * k, b: mixed[2] * k, a: 0.32 - 0.06 * bright };
}

/**
 * @param {string[]} before
 * @param {string[]} after
 * @returns {boolean}
 */
export function asksGrew(before, after) {
    const was = new Set(before || []);
    return (after || []).some(k => !was.has(k));
}

/** @param {SlotStack | undefined} stack @param {string[]} urgent */
export function tour(stack, urgent) {
    if (!stack || stack.members.length < 2 || stack.members.some(k => urgent.includes(k))) return [];
    const primary = stack.members[0];
    return [...stack.members.slice(1).filter(k => k !== stack.front), primary];
}

/** @param {Record<string, SlotStack>} stacks @param {Record<string, string[]>} plans
 * @param {string[]} urgent @param {number} previous @param {string} mode */
export function turn(stacks, plans, urgent, previous, mode) {
    if (mode !== "changes" && mode !== "always") return null;
    for (const side of previous === -1 ? [1, 0, -1] : [-1, 0, 1]) {
        const stack = stacks[side];
        if (!stack || stack.members.length < 2 || stack.members.some(k => urgent.includes(k))) continue;
        const key = mode === "always" ? nextFront(stack.members, stack.front, 1) : plans[side]?.[0];
        if (key && key !== stack.front && stack.members.includes(key)) return {side, key};
    }
    return null;
}
