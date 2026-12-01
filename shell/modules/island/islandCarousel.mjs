// @ts-check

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
    const raw = String(agent || "").trim().toLowerCase();
    const map = /** @type {Record<string, string>} */ ({
        claude: "Claude",
        codex: "Codex",
        cursor: "Cursor",
        antigravity: "Agy",
        agy: "Agy",
        devin: "Devin",
        kiro: "Kiro",
        gemini: "Gemini",
        grok: "Grok",
        opencode: "OpenCode",
        kimi: "Kimi",
        qwen: "Qwen",
        t3: "T3"
    });
    if (map[raw]) return map[raw];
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
 * sessions there are and its most urgent state. Up to `max` of them: all when
 * there are that few; else the most used, with one that needs you always among
 * them. Ordered by state (needs you first), then by use.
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
 */
export function agentStackSummary(sessions, doneCount) {
    const raw = Array.isArray(sessions) ? sessions : [];
    const items = [];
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
 * @param {any[]} sessions
 * @param {number} nowMs
 * @param {number} [maxRows]
 */
export function agentFanRows(sessions, nowMs, maxRows) {
    const cap = Math.max(1, maxRows || 6);
    const sum = agentStackSummary(sessions, 0);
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

/** What the right capsule turns through, nearest the notch first in priority. */
export const HELD_ORDER = ["limits", "music", "custom", "caffeine", "sys", "min"];

/**
 * The split island's lanes, from what is live only (never from the pointer):
 * the agents on the left; on the right one capsule at a time, the carousel's
 * current item among the held ones. A warning leads the held list; a
 * critical one holds the carousel on it.
 * @param {Record<string, boolean>} demand  which capsules have something to show
 * @param {"" | "warn" | "crit"} alert       the loudest active system warning
 * @param {string} key                      the carousel's current item, if still held
 * @returns {{ sides: Record<string, number>, held: string[], current: string, pinned: boolean, overflow: string[] }}
 */
export function heldLanes(demand, alert, key) {
    /** @type {Record<string, number>} */
    const sides = {};
    if (demand && demand.agents) sides.agents = -1;
    const d = demand || {};
    const held = (alert ? ["sys"] : []).concat(HELD_ORDER.filter(k => !(alert && k === "sys"))).filter(k => !!d[k]);
    const pinned = alert === "crit" && held[0] === "sys";
    const current = !held.length ? "" : pinned ? held[0] : held.includes(key) ? key : held[0];
    if (current) sides[current] = 1;
    return { sides, held, current, pinned, overflow: held.filter(k => k !== current) };
}

/**
 * The next item of the right capsule's carousel (wraps; one item stays put).
 * @param {string[]} held
 * @param {string} current
 * @param {number} delta
 */
export function stepHeld(held, current, delta) {
    if (!held || held.length <= 1) return held && held[0] || "";
    const at = Math.max(0, held.indexOf(current));
    return held[stepIndex(at, delta >= 0 ? 1 : -1, held.length)];
}
