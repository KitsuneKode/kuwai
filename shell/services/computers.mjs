// @ts-check
import { duration, elide, plain, shortCommand, spokenDuration } from "./commandDone.mjs";

/** @typedef {{ name: string, host: string, user: string, via: string, port: number, hidden: boolean, up?: boolean | null }} Computer */
/** @typedef {{ window?: [number, string], pids?: number[], link?: string, lasts?: boolean, command?: string, since?: number, more?: number }} Row */
/** @typedef {{ id: string, name: string, at: number, kind: string, command?: string, status?: number | null, seconds?: number }} Event */
/** @typedef {{ computers: Record<string, Row>, events: Event[] }} Live */

export const NOTHING = Object.freeze({ computers: {}, events: [] });

/** @param {string} text @returns {Computer[] | null} */
export function parseList(text) {
    let d;
    try { d = JSON.parse(text); } catch (e) { return null; }
    if (!Array.isArray(d)) return null;
    return d.filter(c => c && typeof c.name === "string" && c.name).map(c => ({
        name: plain(c.name), host: plain(c.host), user: plain(c.user), via: plain(c.via), port: Number(c.port) || 22, hidden: !!c.hidden,
        up: typeof c.up === "boolean" ? c.up : null
    }));
}

/** @param {string} text @returns {Live} */
export function parseLive(text) {
    let d;
    try { d = JSON.parse(text); } catch (e) { d = null; }
    const rows = d && d.computers && typeof d.computers === "object" && !Array.isArray(d.computers) ? d.computers : {};
    /** @type {Record<string, Row>} */
    const computers = {};
    for (const k of Object.keys(rows)) if (rows[k] && typeof rows[k] === "object") computers[k] = rows[k];
    const events = d && Array.isArray(d.events) ? d.events.filter((/** @type {Event} */ e) => e && e.id && e.name && e.kind) : [];
    return { computers, events };
}

/** @param {Event[]} was @param {Event[]} now @returns {Event[]} */
export function fresh(was, now) {
    const seen = new Set(was.map(e => e.id));
    return now.filter(e => !seen.has(e.id));
}

/** @param {Record<string, boolean>} waiting @param {string} name @param {boolean} on @returns {Record<string, boolean>} */
export function mark(waiting, name, on) {
    /** @type {Record<string, boolean>} */
    const out = {};
    for (const k of Object.keys(waiting)) if (k !== name) out[k] = true;
    if (on) out[name] = true;
    return out;
}

/** @param {Computer} c @returns {string} */
export function address(c) {
    return (c.user ? c.user + "@" : "") + c.host + (c.port !== 22 ? ", port " + c.port : "");
}

/** @param {Row | undefined} row @param {number} now @returns {string} */
function work(row, now) {
    if (!row || !row.command) return "";
    const more = row.more ? " and " + row.more + " more" : "";
    return shortCommand(row.command) + more + " · " + duration(Math.floor((now - Number(row.since || now)) / 60000) * 60).replace(/^0 s$/, "just started");
}

/**
 * What one row of the page says.
 * @param {Computer} c @param {Row | undefined} row @param {{ now: number, waiting: boolean, hide: boolean, probed: boolean }} ctx
 * @returns {{ state: string, tone: "good" | "warn" | "off" | "quiet", sub: string, action: string }}
 */
export function face(c, row, ctx) {
    const where = ctx.hide ? "" : address(c), doing = ctx.hide ? "" : work(row, ctx.now);
    const action = row && row.window ? "Show" : "Open";
    if (row && row.window && row.link === "lost") return { state: "Reconnecting", tone: "warn", sub: row.lasts ? "What was running there keeps running" : "What was running there has ended", action };
    if (ctx.waiting) return { state: "Needs you", tone: "warn", sub: doing || where, action };
    if (row && row.window && row.link === "connecting") return { state: "Connecting", tone: "quiet", sub: where, action };
    if (row && row.window) return { state: "Connected", tone: "good", sub: doing || where, action };
    if (row && row.command) return { state: row.link === "lost" ? "Reconnecting" : "Still working", tone: row.link === "lost" ? "warn" : "good", sub: doing || where, action };
    if (c.via) return { state: ctx.hide ? "" : "Through " + c.via, tone: "quiet", sub: where, action };
    if (!ctx.probed) return { state: "", tone: "quiet", sub: where, action };
    return c.up ? { state: "Ready", tone: "good", sub: where, action } : { state: "Not answering", tone: "off", sub: where, action };
}

/**
 * The island's presence: only a computer that is reconnecting, waiting for you, or busy for longer than `after`.
 * @param {Live} live @param {Record<string, boolean>} waiting @param {{ now: number, after: number, hide: boolean }} ctx
 */
export function capsules(live, waiting, ctx) {
    const out = [];
    for (const name of Object.keys(live.computers).sort()) {
        const row = live.computers[name], shown = ctx.hide ? "Computer" : elide(name, 20);
        const base = { name: "computer:" + name, computer: name, icon: "desktop-tower", since: Math.floor(Number(row.since || 0) / 1000), until: Infinity, detail: ctx.hide ? "" : work(row, ctx.now) };
        if (row.link === "lost") out.push(Object.assign({}, base, { icon: "wifi-slash", text: shown, badge: "Reconnecting", detail: row.lasts || row.command ? "What was running there keeps running" : "", tone: "orange", rank: 1 }));
        else if (waiting[name]) out.push(Object.assign({}, base, { text: shown + " needs you", badge: "", tone: "orange", rank: 0 }));
        else if (row.command && ctx.after > 0 && ctx.now - Number(row.since || ctx.now) >= Math.max(ctx.after, 60) * 1000) out.push(Object.assign({}, base, { text: shown, badge: "Working", tone: "", rank: 2 }));
    }
    return out.sort((a, b) => a.rank - b.rank);
}

/** @param {Event} e @param {number} after @param {boolean} watching @returns {boolean} */
export function worthSaying(e, after, watching) {
    if (watching || after <= 0) return false;
    return e.kind !== "done" || Number(e.seconds || 0) >= after;
}

/** @param {Event} e */
export function finished(e) {
    const what = shortCommand(e.command || "") || "Command", known = typeof e.status === "number", failed = known && e.status !== 0;
    const spent = Number(e.seconds || 0);
    return {
        kind: "command", glyph: failed ? "x-circle" : known ? "check-circle" : "terminal-window", known, label: what, value: e.name + " · " + duration(spent), failed, count: 1, at: e.at,
        spoken: what + " on " + e.name + (failed ? " failed after " : known ? " finished after " : " ended after ") + spokenDuration(spent)
    };
}

/** @param {Event} e @param {() => void} open */
export function card(e, open) {
    const what = shortCommand(e.command || ""), lost = e.kind === "lost";
    return { key: "computer:" + e.name, kind: "update", id: e.id, ok: false, icon: lost ? "wifi-slash" : "desktop-tower",
             title: lost ? "Lost the connection to " + e.name : (what || "Something") + " needs you",
             sub: !lost ? "On " + e.name : what ? what + " may still be running there" : "",
             act: { primary: ["Later", () => {}], secondary: ["Open", open] } };
}

/** @param {Computer[]} list @param {(name: string) => void} open @param {() => void} page */
export function actions(list, open, page) {
    return [
        ...list.map(c => ({ name: "Open " + c.name, sub: "A terminal there that survives a dropped connection", also: "ssh computer server remote terminal connect", mark: "desktop-tower", run: () => open(c.name) })),
        { name: "Computers", sub: "The ones you reach over SSH", also: "ssh server remote machines hosts", mark: "desktop-tower", run: page, keep: true }
    ];
}

/** @param {Computer[]} list @returns {{ title: string, sub: string }} */
export function tile(list) {
    return list.length === 1 ? { title: list[0].name, sub: "Into Downloads there" } : { title: "My computers", sub: "Choose one of " + list.length };
}

/** @param {string} reason @returns {{ text: string, open: boolean }} */
export function trouble(reason) {
    switch (reason) {
    case "identity": return { text: "Its host key is new or has changed. Open it in a terminal and check before you send.", open: true };
    case "signin": return { text: "It asks for a password. Open it in a terminal first, then send again.", open: true };
    case "space": return { text: "It has no room left. Nothing was kept there.", open: false };
    case "reach": return { text: "It isn’t answering. Check that it’s awake and on the network.", open: false };
    case "files": return { text: "Choose up to 20 files or folders you can read.", open: false };
    case "many": return { text: "That folder has too many files to send in one go.", open: false };
    case "changed": return { text: "A file changed while it was being sent. Try again.", open: false };
    case "unknown": return { text: "It’s no longer in your SSH settings.", open: false };
    default: return { text: "The transfer stopped. Nothing half sent was kept there.", open: false };
    }
}

/** @param {string} line @returns {{ state: string, count: number, total: number, reason: string }} */
export function step(line) {
    try {
        const d = JSON.parse(line);
        if (["sending", "done", "failed"].includes(d.state)) return { state: d.state, count: Number(d.count) || 0, total: Number(d.total) || 0, reason: String(d.reason || "") };
    } catch (e) { return { state: "failed", count: 0, total: 0, reason: "failed" }; }
    return { state: "failed", count: 0, total: 0, reason: "failed" };
}
