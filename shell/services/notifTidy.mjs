// @ts-check
import * as Web from "./notifWeb.mjs";

/**
 * @typedef {{
 *   app?: string, title?: string, body?: string, status?: string,
 *   popup?: boolean, discard?: boolean, time: number, urgency?: number, expireMs?: number, seen?: boolean,
 *   notification?: unknown
 * }} TidyItem
 * @typedef {{
 *   alive?: boolean,
 *   items?: { title?: string }[],
 *   rawItems?: { status?: string, at?: string }[],
 *   rawFinished?: number
 * }} T3Feed
 */

const HOUR = 3600000;

/** @param {unknown} s @returns {string} */
export function norm(s) {
    return String(s || "").replace(/<[^>]*>/g, "").replace(/\s+/g, " ").trim();
}

/** @param {TidyItem | null | undefined} a @param {TidyItem | null | undefined} b @returns {boolean} */
export function sameMessage(a, b) {
    return !!a && !!b && a.app === b.app && !Web.service(a.app) && norm(a.title) === norm(b.title) && norm(a.body) === norm(b.body) && norm(a.status) === norm(b.status);
}

/** @param {{ title?: string, body?: string }} a @param {{ title?: string, body?: string }} b @param {boolean} [progress] @returns {"same" | "quiet" | "news"} */
export function changeOf(a, b, progress) {
    const was = norm(a.title) + "\n" + norm(a.body);
    const now = norm(b.title) + "\n" + norm(b.body);
    if (was === now) return "same";
    return progress || was.replace(/\d+/g, "#") === now.replace(/\d+/g, "#") ? "quiet" : "news";
}

/** @param {Record<string, unknown> | null | undefined} hints @returns {number} */
export function partOf(hints) {
    const v = hints ? hints.value : undefined;
    const n = typeof v === "number" || (typeof v === "string" && v !== "") ? Number(v) : NaN;
    return Number.isFinite(n) && n >= 0 ? Math.min(1, n / 100) : -1;
}

/** @param {unknown} src @returns {string} */
export function pictureOf(src) {
    const s = String(src || "");
    return s.startsWith("image://icon/") ? s.slice("image://icon/".length) : s;
}

/** @typedef {{ app?: string, popup?: boolean, leaving?: boolean, flung?: boolean, waiting?: boolean }} OnScreen */

/**
 * @template {OnScreen} T
 * @param {ReadonlyArray<T>} items @param {OnScreen} fresh @param {boolean} held @param {(i: T) => boolean} keep @returns {T[]}
 */
export function superseded(items, fresh, held, keep) {
    return items.filter(i => i.popup && !i.leaving && !i.flung && i.app === fresh.app && !keep(i) && (!held || i.waiting));
}

/**
 * @template {OnScreen} T
 * @param {ReadonlyArray<T>} newestFirst @param {number} max @param {boolean} held @param {(i: T) => boolean} keep @returns {T[]}
 */
export function overflow(newestFirst, max, held, keep) {
    const shown = newestFirst.filter(i => i.popup && !i.leaving && !i.flung);
    const spare = shown.slice(1).reverse().filter(i => !keep(i) && (!held || i.waiting));
    return spare.slice(0, Math.max(0, shown.length - max));
}

/** @param {TidyItem[] | null | undefined} items @param {TidyItem} fresh @returns {TidyItem[]} */
export function repeats(items, fresh) {
    return (items || []).filter(i => i !== fresh && !i.popup && !i.discard && sameMessage(i, fresh));
}

/** @param {unknown} title @returns {string} */
export function threadKey(title) {
    return norm(title).slice(0, 80).toLowerCase();
}

/** @param {TidyItem[] | null | undefined} items @param {T3Feed | null | undefined} t3 @param {number} now @returns {TidyItem[]} */
export function t3Settled(items, t3, now) {
    if (!t3 || !t3.alive) return [];
    const listed = (t3.items || []).map(r => threadKey(r.title));
    const ended = (t3.rawItems || []).filter(r => r.status === "completed" || r.status === "failed");
    const everyEndedListed = (t3.rawFinished || 0) <= ended.length;
    const oldestListed = ended.reduce((m, r) => Math.min(m, Date.parse(r.at || "") || Infinity), Infinity);
    return (items || []).filter(i => i.app === "T3 Code" && !!i.status && (!i.popup || i.expireMs === 0) && !i.discard && !!norm(i.title)
        && now - i.time > HOUR / 30
        && listed.indexOf(threadKey(i.title)) < 0
        && (everyEndedListed || i.time >= oldestListed));
}

/** @param {TidyItem} i @returns {boolean} */
export function isSudoAsk(i) {
    return i.app === "Sudo" || /is asking for your password/i.test(norm(i.body));
}

/** @param {TidyItem[] | null | undefined} items @param {number} now @param {number} lastSeen @param {number} keepSeenHours @returns {TidyItem[]} */
export function expired(items, now, lastSeen, keepSeenHours) {
    return (items || []).filter(i => {
        if (i.popup || i.discard) return false;
        const age = now - i.time;
        const seen = i.time <= lastSeen || !!i.seen;
        if (isSudoAsk(i)) return age > HOUR / 6;
        if (!seen) return false;
        if (Number(i.urgency) === 0) return age > HOUR;
        return keepSeenHours > 0 && age > keepSeenHours * HOUR;
    });
}

/** @param {TidyItem[] | null | undefined} items @returns {TidyItem[]} */
export function olderTwins(items) {
    /** @type {TidyItem[]} */
    const kept = [];
    /** @type {TidyItem[]} */
    const out = [];
    for (const i of [...(items || [])].sort((a, b) => b.time - a.time)) {
        if (i.popup || i.discard) continue;
        if (kept.some(k => sameMessage(k, i))) out.push(i);
        else kept.push(i);
    }
    return out;
}

/** @param {TidyItem[] | null | undefined} items @param {number} keep @returns {TidyItem[]} */
export function pastLive(items, keep) {
    return (items || []).slice(Math.max(0, keep)).filter(i => !!i.notification && !i.popup && !i.discard);
}

const IMAGE_LINE = /^[ \t]*(View image|Follow image link)[ \t]*:.*$/gim;
const CAPTION = /^([ \t]*)Caption[ \t]*:[ \t]*/gim;
const BRACKETED_URL = /[ \t]*\(\s*(https?:\/\/|www\.)[^)]*\)/gi;
const SITE_STUB = /[ \t]*\(\s*[^\s()]+…\s*\)/g;
const STUB_LINE = /^\s*(?:[^\s]+\.[a-z]{2,}[^\s]*…|\[image:[^\]]*\]|\[cid:[^\]]*\])\s*$/i;

/** @param {unknown} text @returns {string} */
export function preview(text) {
    const lines = String(text || "")
        .replace(/\r\n?/g, "\n")
        .replace(IMAGE_LINE, "")
        .replace(CAPTION, "$1")
        .replace(BRACKETED_URL, "")
        .replace(SITE_STUB, "")
        .split("\n")
        .map(l => l.replace(/[ \t]+$/, ""))
        .filter(l => !STUB_LINE.test(l));
    return lines.join("\n").replace(/\n[ \t]*\n(?:[ \t]*\n)+/g, "\n\n").trim();
}
