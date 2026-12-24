// @ts-check

/** One agent's question, as the helper holds it. @typedef {{ id: string, sid: string, agent: string, tool: string, kind: string, what: string, cwd: string,
 *   project: string, title: string, pane: string, hold: boolean, cut: boolean, waits: boolean, ancestors: number[], since: number, until: number }} Ask */
/** @typedef {{ busy: boolean, done: string, why: string }} Answer */
/** @typedef {{ asks: Ask[], held: Record<string, boolean>, answers: Record<string, Answer> }} State */
/** @typedef {{ pid?: number, address?: string }} Win */
/** @typedef {{ away: boolean, on: string[], off: boolean, elsewhere: boolean, seen: "front" | "behind" | "unknown" }} Where */

export const NONE = /** @type {State} */ ({ asks: [], held: {}, answers: {} });
const ID = /^[0-9a-f]{32}$/;
const KINDS = ["command", "write", "read", "network"];

/** @param {any} a @returns {a is Ask} */
function whole(a) {
    return !!a && typeof a === "object" && ID.test(a.id) && KINDS.indexOf(a.kind) >= 0
        && ["sid", "agent", "tool", "what", "cwd", "project", "title", "pane"].every(k => typeof a[k] === "string") && a.sid !== "" && a.what.trim() !== ""
        && ["hold", "cut", "waits"].every(k => typeof a[k] === "boolean")
        && Array.isArray(a.ancestors) && a.ancestors.every(Number.isInteger) && a.since > 0 && a.until > a.since;
}

/** Which agents the owner lets the island answer, from the file `kuwai agents connect` writes. @param {string} text @returns {string[]} */
export function allowedAgents(text) {
    try {
        const d = JSON.parse(text);
        return d && Array.isArray(d.agents) ? d.agents.filter((/** @type {unknown} */ x) => typeof x === "string" && /^[a-z0-9-]{1,32}$/.test(x)) : [];
    } catch (e) { return []; }
}

/** What one line from the helper changes. A line that isn't whole changes nothing. @param {State} s @param {string} line @returns {State} */
export function heard(s, line) {
    let d;
    try { d = JSON.parse(line); } catch (e) { return s; }
    if (d && d.event === "asks" && Array.isArray(d.asks)) {
        const asks = d.asks.filter(whole);
        /** @type {Record<string, boolean>} */
        const held = {};
        for (const a of asks) if (s.held[a.id]) held[a.id] = true;
        return { asks, held, answers: s.answers };
    }
    if (d && d.event === "done" && ID.test(d.id) && s.answers[d.id] && s.answers[d.id].busy) {
        const choice = d.choice === "allow" || d.choice === "deny" ? d.choice : "";
        return withAnswer(s, d.id, d.ok === true && choice ? { busy: false, done: choice, why: "" } : { busy: false, done: "", why: d.why === "changed" ? "changed" : "hook" });
    }
    return s;
}

/** @param {State} s @param {string} id @param {Answer} a @returns {State} */
function withAnswer(s, id, a) { return { asks: s.asks, held: s.held, answers: Object.assign({}, s.answers, { [id]: a }) }; }

/** The helper is gone, and every question with it: none of them was answered. @param {State} s @returns {State} */
export function lost(s) {
    let out = /** @type {State} */ ({ asks: [], held: {}, answers: s.answers });
    for (const id in s.answers) if (s.answers[id].busy) out = withAnswer(out, id, { busy: false, done: "", why: "hook" });
    return out;
}

/** Outcomes that were read go, one still on its way stays. @param {State} s @returns {State} */
export function tidied(s) {
    /** @type {Record<string, Answer>} */
    const answers = {};
    for (const id in s.answers) if (s.answers[id].busy) answers[id] = s.answers[id];
    return { asks: s.asks, held: s.held, answers };
}

/**
 * Whether the agent's own window has the keyboard. Several windows of one terminal share a process, so none of them may.
 * @param {Win[]} windows @param {number[]} ancestors @param {string} active @returns {Where["seen"]}
 */
export function seenIn(windows, ancestors, active) {
    const bare = (/** @type {unknown} */ x) => String(x || "").replace(/^0x/, "");
    for (const pid of ancestors) {
        const mine = windows.filter(w => w.pid === pid);
        if (mine.length) return mine.some(w => bare(w.address) !== "" && bare(w.address) === bare(active)) ? "front" : "behind";
    }
    return "unknown";
}

/** Whether the island asks this, or leaves it to the agent at once. @param {Ask} ask @param {Where} w @returns {"hold" | "pass"} */
export function verdict(ask, w) {
    if (w.away || w.off || w.elsewhere || w.on.indexOf(ask.agent) < 0 || w.seen === "front") return "pass";
    return w.seen === "unknown" && ask.waits ? "pass" : "hold";
}

/** What to tell the helper about each question now. @param {State} s @param {(a: Ask) => Where} where @returns {{ state: State, say: { do: string, id: string }[] }} */
export function settle(s, where) {
    const held = Object.assign({}, s.held);
    const say = [], asks = [];
    for (const a of s.asks) {
        if (verdict(a, where(a)) === "pass") {
            delete held[a.id];
            say.push({ do: "pass", id: a.id });
            continue;
        }
        asks.push(a);
        if (!held[a.id]) { held[a.id] = true; say.push({ do: "hold", id: a.id }); }
    }
    return { state: { asks, held, answers: s.answers }, say };
}

/**
 * One yes or no, for the words that were on the card. Nothing to say when the question went, changed, or was answered.
 * @param {State} s @param {string} id @param {string} choice @param {string} what @returns {{ state: State, say: { do: string, id: string, choice: string, what: string } | null }}
 */
export function answered(s, id, choice, what) {
    const ask = s.asks.find(a => a.id === id);
    if (!ask || !s.held[id] || s.answers[id] || (choice !== "allow" && choice !== "deny") || (choice === "allow" && ask.cut)) return { state: s, say: null };
    if (ask.what !== what) return { state: withAnswer(s, id, { busy: false, done: "", why: "changed" }), say: null };
    return { state: withAnswer(s, id, { busy: true, done: "", why: "" }), say: { do: "answer", id, choice, what } };
}

/** The question a session is on, the one that has waited longest first. @param {State} s @param {string} sid @returns {Ask | null} */
export function askFor(s, sid) {
    if (!sid) return null;
    return s.asks.filter(a => a.sid === sid && s.held[a.id]).sort((a, b) => a.since - b.since)[0] || null;
}

/** The sessions the hooks report, with each open question on its own session. @param {any[]} feed @param {State} s @returns {any[]} */
export function overlay(feed, s) {
    const sids = [...new Set(s.asks.filter(a => s.held[a.id]).map(a => a.sid))];
    if (!sids.length) return feed;
    const on = (/** @type {any} */ row, /** @type {Ask} */ a) => Object.assign({}, row, { state: "waiting", ask: "approval", asking: true, question: a.what, since: a.since, updated_at: a.since, ttl: 1800 });
    const out = feed.map(d => { const a = askFor(s, d && d.id); return a ? on(d, a) : d; });
    for (const sid of sids) {
        const a = /** @type {Ask} */ (askFor(s, sid));
        if (!feed.some(d => d && d.id === sid))
            out.push(on({ id: sid, agent: a.agent, title: a.title || a.project, project: a.project, cwd: a.cwd, ancestors: a.ancestors, pane: a.pane }, a));
    }
    return out;
}
