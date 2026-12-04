// @ts-check

/**
 * @typedef {{
 *   app?: string, title?: string, body?: string, status?: string,
 *   popup?: boolean, discard?: boolean, time: number, urgency?: number,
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
    return !!a && !!b && a.app === b.app && norm(a.title) === norm(b.title) && norm(a.body) === norm(b.body) && norm(a.status) === norm(b.status);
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
    return (items || []).filter(i => i.app === "T3 Code" && !!i.status && !i.popup && !i.discard && !!norm(i.title)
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
        const seen = i.time <= lastSeen;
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
