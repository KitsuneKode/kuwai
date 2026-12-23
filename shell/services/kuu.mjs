// @ts-check

const HOLD = { did: 1800, ring: 2600, tell: 6000, miss: 3000, not: 3000, failed: 4000, ask: 30000, doing: 9000 };
const KEPT = new Set(["listening", "ready", "partial", "heard", "silence", "pass", "quiet", "draft", "ignored"]);

/** @typedef {{ event: string, line: string, outcome?: string, speak?: boolean, untrusted?: boolean, ask?: string, options?: string[], ceremony?: boolean, status?: string }} KuuEvent
 * @typedef {{ pose: string, line: string, verified: boolean, ring: boolean, hold: number, ask: string, options: string[] }} KuuCue */

/** One line from Kuu's process, or null when it isn't one.
 * @param {string} raw @returns {KuuEvent | null} */
export function parse(raw) {
    if (typeof raw !== "string" || raw.length > 16384) return null;
    try {
        const e = JSON.parse(raw);
        return e && typeof e === "object" && !Array.isArray(e) && typeof e.event === "string" ? Object.assign({}, e, { line: typeof e.line === "string" ? e.line : "" }) : null;
    } catch (err) {
        return null;
    }
}

/** What Kuu shows for an event; undefined keeps what is there, null goes back to listening.
 * @param {KuuEvent} e @returns {KuuCue | null | undefined} */
export function cue(e) {
    /** @param {string} pose @param {number} hold @param {Partial<KuuCue>} [more] @returns {KuuCue} */
    const show = (pose, hold, more) => Object.assign({ pose, line: e.line, verified: false, ring: false, hold, ask: "", options: [] }, more);
    const talks = e.speak === true;
    if (e.event === "listening" || e.event === "ready" || e.event === "pass") return null;
    if (KEPT.has(e.event)) return undefined;
    switch (e.event) {
    case "doing": return show("think", HOLD.doing);
    case "ask": return show("ask", HOLD.ask, { ask: String(e.ask || ""), options: Array.isArray(e.options) ? e.options.map(String).slice(0, 5) : [] });
    case "approval": return show("ask", HOLD.ask);
    case "found": return show("done", HOLD.ring, { verified: true, ring: true });
    case "error": case "unavailable": return show("failed", HOLD.failed);
    case "receipt":
        if (e.outcome === "did" || e.status === "done") return show("done", e.ceremony ? HOLD.ring : HOLD.did, { verified: true, ring: e.ceremony === true });
        return e.outcome === "not" ? show("rest", HOLD.not) : show("failed", HOLD.failed);
    case "reply":
        if (e.outcome === "miss") return show("miss", HOLD.miss);
        if (e.outcome === "failed") return show("failed", HOLD.failed);
        if (e.outcome === "not") return show("rest", HOLD.not);
        return show(talks ? "speak" : "done", HOLD.tell);
    case "reading": case "point": case "watching": return show(talks ? "speak" : "done", HOLD.tell);
    }
    return undefined;
}

/** Why Kuu may not run now, or "". @param {{ locked: boolean, away: boolean, sharing: boolean }} s */
export function barred(s) {
    return s.locked ? "locked" : s.away ? "away" : s.sharing ? "sharing" : "";
}

/** @param {{ bin: string, mic: boolean, voice: boolean }} o @returns {string[]} */
export function command(o) {
    return ["sh", "-c", '"$1/kuwai-act" lease grant agent:kuu-session --ttl 1800 >/dev/null && shift && exec setpriv --pdeathsig TERM -- "$@"', "sh", o.bin,
        o.bin + "/kuwai-kuu", "--events", "--desktop", "--overlay"].concat(o.mic ? ["--duplex"] : ["--idle", "45"], o.voice ? [] : ["--quiet"]);
}
