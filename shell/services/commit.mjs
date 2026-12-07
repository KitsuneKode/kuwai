// @ts-check

/**
 * One way to commit an action, whatever the surface:
 *
 *   tap   press ──▶ done (commit)
 *   hold  press ──▶ holding ──timeout (holdMs held)──▶ done (commit)
 *         holding ──release early──▶ idle (progress kept, drains in the view)
 *         holding ──blur / cancel──▶ idle (cancel)
 *   arm   press ──▶ armed ──press again──▶ done (commit)
 *         armed ──timeout (armMs) / blur / cancel──▶ idle (cancel)
 *   undo  press ──▶ pending (stage) ──timeout (undoMs, hover pauses)──▶ done (commit)
 *         pending ──undo──▶ idle (undo)
 *
 * Done is final: a press after it is a no-op until `reset`.
 * @typedef {"tap" | "hold" | "undo" | "arm"} Kind
 * @typedef {"idle" | "holding" | "armed" | "pending" | "done"} Phase
 * @typedef {{ kind: Kind, holdMs: number, undoMs: number, armMs: number }} Policy
 * @typedef {{ phase: Phase, policy: Policy, since: number, held: number, left: number, paused: boolean }} Commit
 * @typedef {"press" | "release" | "blur" | "timeout" | "undo" | "cancel" | "hoverIn" | "hoverOut"} Event
 * @typedef {"" | "commit" | "stage" | "undo" | "cancel" | "arm"} Effect
 * @typedef {{ state: Commit, effect: Effect }} Step
 */

const KINDS = ["tap", "hold", "undo", "arm"];
const HOLD_MS = 800;
const UNDO_MS = 6000;

/** @param {unknown} n @param {number} fallback @returns {number} */
function ms(n, fallback) {
    const v = Number(n);
    return Number.isFinite(v) && v > 0 ? v : fallback;
}

/**
 * @param {string} kind
 * @param {{ holdMs?: number, undoMs?: number, armMs?: number }} [opts]
 * @returns {Policy}
 */
export function policy(kind, opts = {}) {
    const k = /** @type {Kind} */ (KINDS.indexOf(kind) >= 0 ? kind : "tap");
    const undoMs = ms(opts.undoMs, UNDO_MS);
    return { kind: k, holdMs: ms(opts.holdMs, HOLD_MS), undoMs: undoMs, armMs: ms(opts.armMs, undoMs) };
}

/** @param {Policy} p @returns {Commit} */
export function initial(p) {
    return { phase: "idle", policy: p, since: 0, held: 0, left: 0, paused: false };
}

/** @param {Commit} s @returns {Commit} */
export function reset(s) {
    return initial(s.policy);
}

/**
 * A hold that has drained in the view since it was let go starts again from there.
 * @param {Commit} s @param {number} held @returns {Commit}
 */
export function drained(s, held) {
    return s.phase === "idle" ? next(s, { held: Math.max(0, Math.min(1, Number(held) || 0)) }) : s;
}

/** @param {Commit} s @param {Partial<Commit>} patch @returns {Commit} */
function next(s, patch) {
    return Object.assign({}, s, patch);
}

/** @param {Commit} s @param {Effect} [effect] @returns {Step} */
function stay(s, effect = "") {
    return { state: s, effect: effect };
}

/** @param {Commit} s @param {number} now @returns {number} */
function holdProgress(s, now) {
    return Math.max(0, Math.min(1, (now - s.since) / s.policy.holdMs));
}

/** @param {Commit} s @param {number} now @returns {number} */
function undoLeft(s, now) {
    return s.paused ? s.left : Math.max(0, s.left - (now - s.since));
}

/**
 * @param {Commit} s
 * @param {Event} event
 * @param {number} now
 * @returns {Step}
 */
export function step(s, event, now) {
    if (s.phase === "done") return stay(s);
    const p = s.policy;
    if (event === "cancel") return s.phase === "idle" && s.held === 0 ? stay(s) : stay(reset(s), s.phase === "idle" ? "" : "cancel");
    switch (p.kind) {
    case "tap":
        return event === "press" ? stay(next(s, { phase: "done", since: now }), "commit") : stay(s);
    case "hold":
        if (s.phase === "idle") {
            if (event !== "press") return stay(s);
            return stay(next(s, { phase: "holding", since: now - s.held * p.holdMs, held: s.held }));
        }
        if (event === "blur") return stay(reset(s), "cancel");
        if (event === "release" || event === "timeout") {
            const h = holdProgress(s, now);
            if (h >= 1) return stay(next(s, { phase: "done", held: 1, since: now }), "commit");
            return event === "release" ? stay(next(s, { phase: "idle", held: h, since: now })) : stay(s);
        }
        return stay(s);
    case "arm":
        if (s.phase === "idle") return event === "press" ? stay(next(s, { phase: "armed", since: now }), "arm") : stay(s);
        if (event === "press") return now - s.since < p.armMs ? stay(next(s, { phase: "done", since: now }), "commit") : stay(next(s, { since: now }), "arm");
        if (event === "blur") return stay(reset(s), "cancel");
        if (event === "timeout" && now - s.since >= p.armMs) return stay(reset(s), "cancel");
        return stay(s);
    case "undo":
        if (s.phase === "idle") return event === "press" ? stay(next(s, { phase: "pending", since: now, left: p.undoMs, paused: false }), "stage") : stay(s);
        if (event === "undo") return stay(reset(s), "undo");
        if (event === "hoverIn" && !s.paused) return stay(next(s, { left: undoLeft(s, now), since: now, paused: true }));
        if (event === "hoverOut" && s.paused) return stay(next(s, { since: now, paused: false }));
        if (event === "timeout" && undoLeft(s, now) <= 0) return stay(next(s, { phase: "done", left: 0, since: now }), "commit");
        return stay(s);
    }
    return stay(s);
}

/**
 * How far along: a hold's fill (0 → 1), an undo's drain (1 → 0, what is left),
 * an arm's 1 while armed.
 * @param {Commit} s @param {number} now @returns {number}
 */
export function progress(s, now) {
    switch (s.phase) {
    case "holding": return holdProgress(s, now);
    case "pending": return s.policy.undoMs > 0 ? undoLeft(s, now) / s.policy.undoMs : 0;
    case "armed": return 1;
    case "done": return s.policy.kind === "undo" ? 0 : 1;
    default: return s.policy.kind === "hold" ? s.held : 0;
    }
}

/**
 * Milliseconds until a `timeout` should be sent, or -1 when nothing waits
 * (idle, done, or an undo paused under the pointer).
 * @param {Commit} s @param {number} now @returns {number}
 */
export function due(s, now) {
    switch (s.phase) {
    case "holding": return Math.max(0, s.since + s.policy.holdMs - now);
    case "armed": return Math.max(0, s.since + s.policy.armMs - now);
    case "pending": return s.paused ? -1 : undoLeft(s, now);
    default: return -1;
    }
}
