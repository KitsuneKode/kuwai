// @ts-check
// Moments' small rules that don't need the shell, so `bun test` can hold
// them (tests/shell/moments.test.mjs). Loaded as written: no build step.

/**
 * What Moments said about calendar events ("Standup · in 10 min", "Now"),
 * minus events that started more than an hour ago. Keys are
 * "<start ms>|<title>|<10|0>". Unchanged input comes back as is (no
 * property change for the shell when there's nothing to forget).
 * @param {Record<string, boolean>} announced
 * @param {number} now  epoch ms
 * @returns {Record<string, boolean>}
 */
export function forgetAnnounced(announced, now) {
    const keep = /** @type {Record<string, boolean>} */ ({});
    let dropped = false;
    for (const k of Object.keys(announced || {})) {
        const start = Number(k.split("|")[0]);
        if (Number.isFinite(start) && start < now - 3600000) dropped = true;
        else keep[k] = announced[k];
    }
    return dropped ? keep : announced;
}

/**
 * @param {{ sticky?: boolean } | null | undefined} now  the moment showing
 * @param {number} currentInterval
 * @param {boolean} held
 * @returns {number}
 */
export function nextHideInterval(now, currentInterval, held) {
    if (held || !now) return currentInterval;
    if (now.sticky) return currentInterval;
    return Math.min(currentInterval, 2000);
}

/**
 * @param {{ queue?: unknown[] } | null | undefined} state
 * @returns {{ now: null, held: boolean, queue: unknown[], startGap: boolean }}
 */
export function dismissMoment(state) {
    return {
        now: null,
        held: false,
        queue: state && Array.isArray(state.queue) ? state.queue : [],
        startGap: !!(state && Array.isArray(state.queue) && state.queue.length > 0)
    };
}

/**
 * What happened while you were away, in one line for the notch, or null when
 * nothing did (then the plain welcome stays). Waiting on you leads.
 * @param {{ waiting: number, done: number, alerts: number, failed?: number, limited?: number }} c
 * @returns {{ label: string, value: string, tone: string, opens: string } | null}
 */
export function awaySummary(c) {
    const w = Math.max(0, c.waiting | 0), d = Math.max(0, c.done | 0), a = Math.max(0, c.alerts | 0);
    const f = Math.max(0, (c.failed || 0) | 0), l = Math.max(0, (c.limited || 0) | 0);
    if (!w && !d && !a && !f && !l) return null;
    const parts = [];
    if (w) parts.push(w + (w === 1 ? " needs you" : " need you"));
    if (f) parts.push(f + " failed");
    if (l) parts.push(l + " hit a limit");
    if (d) parts.push(d + " finished");
    if (a) parts.push(a + (a === 1 ? " alert" : " alerts"));
    return { label: "While you were away", value: parts.join(" · "), tone: w ? "attention" : a || f || l ? "caution" : "done",
             opens: w || d || f || l ? "agents" : "center" };
}

export const AMBIENT = ["agent", "update", "break", "hello", "command"];

/** @param {string | undefined} kind @returns {boolean} */
export function isAmbient(kind) {
    const k = String(kind || "");
    return AMBIENT.indexOf(k) >= 0 || k.indexOf("limit:") === 0;
}

/** @param {{ kind?: string, sticky?: boolean, asks?: boolean }} m @param {{ muted: boolean, fullscreen: boolean }} ctx @returns {boolean} */
export function allowedMoment(m, ctx) {
    const asks = !!m.sticky || !!m.asks;
    if (ctx.muted) return !(m.kind === "agent" || isAmbient(m.kind));
    if (ctx.fullscreen && !asks && isAmbient(m.kind)) return false;
    return true;
}

/**
 * What the notch says as a share begins or ends. The compositor already
 * announces the start.
 * @param {boolean} on
 * @param {boolean} dnd
 * @returns {{ kind: string, glyph: string, label: string, value: string } | null}
 */
export function shareMoment(on, dnd) {
    if (on) return null;
    return { kind: "focus", glyph: "screencast", label: "Sharing ended", value: dnd ? "Do Not Disturb is still on" : "Notifications are back" };
}

/**
 * Whether an arriving moment takes the notch from the one showing, which goes
 * next: "Copied" and hello answer you; an agent outranks a finished command.
 * @param {{ kind?: string } | null | undefined} now
 * @param {{ kind?: string }} m
 * @returns {boolean}
 */
export function cutsIn(now, m) {
    if (!now || now.kind === m.kind) return false;
    if (m.kind === "copied" || m.kind === "hello") return true;
    return now.kind === "command" && m.kind === "agent";
}

/**
 * Whether an arriving moment waits behind a sticky one (an agent waiting on
 * you) instead of pushing it aside: a finished command does.
 * @param {{ sticky?: boolean } | null | undefined} now
 * @param {{ kind?: string }} m
 * @returns {boolean}
 */
export function waitsBehind(now, m) {
    return !!(now && now.sticky) && m.kind === "command";
}

/** @param {{ sticky?: boolean, asks?: boolean, waits?: boolean, kind?: string } | null | undefined} m @returns {boolean} */
export function outlasts(m) {
    return !!m && (!!m.sticky || !!m.asks || !!m.waits || m.kind === "error");
}

/**
 * @param {{ label: string, still?: string, icon?: string, key?: string, act?: [string, () => void] }} f
 * @param {number} id
 */
export function failedCard(f, id) {
    const close = () => {};
    return { key: "failed:" + (f.key || f.label), kind: "update", id: id, ok: false, failed: true, icon: f.icon || "warning",
             title: f.label, sub: f.still || "",
             act: f.act ? { secondary: f.act, primary: ["Close", close] } : { primary: ["Close", close] } };
}

/** @param {boolean} splitOwnsNeeds @returns {"capsule" | "notch"} */
export function limitGoesTo(splitOwnsNeeds) {
    return splitOwnsNeeds ? "capsule" : "notch";
}
