// @ts-check

/**
 * A single limit item shown in the right-side island limit carousels.
 * @typedef {{ key: string, id: string, brand: string, tint: string, name: string, account: string, resetsAt: number, windowLabel: string, source: string }} LimitEntry
 */

/**
 * Compact duration string ("3d", "15h", "42m", "1m").
 * @param {number} ms
 * @returns {string}
 */
export function compactDuration(ms) {
    if (!isFinite(ms) || ms <= 0) return "";
    const d = Math.floor(ms / 86400000);
    const h = Math.floor(ms / 3600000);
    const m = Math.max(1, Math.ceil(ms / 60000));
    return d > 0 ? d + "d" : h > 0 ? h + "h" : m + "m";
}

/**
 * What was said about limits, without the windows that went because their agent was turned off:
 * those never report a reset, and a reset must not be announced for them.
 * @template T @param {Record<string, T>} told @param {string[]} gone @returns {Record<string, T>}
 */
export function forgetTold(told, gone) {
    /** @type {Record<string, T>} */
    const out = {};
    for (const k of Object.keys(told || {}))
        if (!gone.some(g => k === g || k === "lapse:" + g)) out[k] = told[k];
    return out;
}

/**
 * Partition exhausted quota entries (and any extra session-reported limits) into
 * two disjoint, deduplicated lists for the right-side island pills:
 *   - resettingSoon: resetsAt in (now, now + soonMs], soonest first
 *   - exhaustedLater: resetsAt > now + soonMs or unknown (0), soonest first
 *
 * Deduplicates by provider+account (keeping the soonest known reset). If an
 * agent session reports a limit for a provider that already has a quota entry,
 * the richer quota entry wins.
 *
 * @param {LimitEntry[]} quotaExhausted
 * @param {LimitEntry[]} sessionLimited
 * @param {number} now
 * @param {number} soonMs
 * @returns {{ resettingSoon: LimitEntry[], exhaustedLater: LimitEntry[] }}
 */
export function partitionLimits(quotaExhausted, sessionLimited, now, soonMs) {
    /** @type {Record<string, LimitEntry>} */
    const byKey = {};
    /** @type {Record<string, boolean>} */
    const quotaProviders = {};

    for (const x of quotaExhausted || []) {
        if (!x || !x.name) continue;
        const r = Number(x.resetsAt || 0);
        if (r > 0 && r <= now) continue;
        const pid = String(x.id || x.name).toLowerCase();
        quotaProviders[pid] = true;
        const dedup = pid + "|" + String(x.account || "").toLowerCase();
        const prev = byKey[dedup];
        const prevR = prev && prev.resetsAt > 0 ? prev.resetsAt : Infinity;
        const nextR = r > 0 ? r : Infinity;
        if (!prev || nextR < prevR) {
            byKey[dedup] = {
                key: x.key || dedup,
                id: x.id || pid,
                brand: x.brand || "",
                tint: x.tint || "",
                name: x.name,
                account: x.account || "",
                resetsAt: r,
                windowLabel: x.windowLabel || "",
                source: x.source || "quota"
            };
        }
    }

    for (const x of sessionLimited || []) {
        if (!x || !x.name) continue;
        const r = Number(x.resetsAt || 0);
        if (r > 0 && r <= now) continue;
        const pid = String(x.id || x.name).toLowerCase();
        if (quotaProviders[pid]) continue;
        const dedup = pid + "|" + String(x.account || "").toLowerCase();
        const prev = byKey[dedup];
        const prevR = prev && prev.resetsAt > 0 ? prev.resetsAt : Infinity;
        const nextR = r > 0 ? r : Infinity;
        if (!prev || nextR < prevR) {
            byKey[dedup] = {
                key: x.key || dedup,
                id: x.id || pid,
                brand: x.brand || "",
                tint: x.tint || "",
                name: x.name,
                account: x.account || "",
                resetsAt: r,
                windowLabel: x.windowLabel || "",
                source: x.source || "agent"
            };
        }
    }

    /** @type {LimitEntry[]} */
    const resettingSoon = [];
    /** @type {LimitEntry[]} */
    const exhaustedLater = [];
    const windowMs = soonMs > 0 ? soonMs : 15 * 60000;

    for (const k of Object.keys(byKey)) {
        const entry = byKey[k];
        if (entry.resetsAt > now && entry.resetsAt - now <= windowMs) {
            resettingSoon.push(entry);
        } else {
            exhaustedLater.push(entry);
        }
    }

    /** @param {LimitEntry} a @param {LimitEntry} b */
    const cmp = (a, b) => {
        const ar = a.resetsAt > now ? a.resetsAt : Infinity;
        const br = b.resetsAt > now ? b.resetsAt : Infinity;
        return (ar - br) || a.name.localeCompare(b.name);
    };
    resettingSoon.sort(cmp);
    exhaustedLater.sort(cmp);
    return { resettingSoon, exhaustedLater };
}

/**
 * One capsule's worth: when you can carry on (the soonest known reset), whether
 * that is within the soon window, and each provider once with how many of its
 * accounts are out.
 * @param {{ resettingSoon: LimitEntry[], exhaustedLater: LimitEntry[] }} part
 * @param {number} now
 * @returns {{ tone: string, label: string, at: number, providers: { id: string, brand: string, tint: string, name: string, count: number }[], items: LimitEntry[] }}
 */
export function summarizeLimits(part, now) {
    const items = [...(part && part.resettingSoon || []), ...(part && part.exhaustedLater || [])];
    if (!items.length) return { tone: "", label: "", at: 0, providers: [], items: [] };
    const at = items.reduce((m, e) => e.resetsAt > now && (!m || e.resetsAt < m) ? e.resetsAt : m, 0);
    /** @type {Record<string, { id: string, brand: string, tint: string, name: string, count: number }>} */
    const by = {};
    /** @type {{ id: string, brand: string, tint: string, name: string, count: number }[]} */
    const providers = [];
    for (const e of items) {
        const k = String(e.id || e.name).toLowerCase();
        if (!by[k]) providers.push(by[k] = { id: e.id, brand: e.brand, tint: e.tint, name: e.name, count: 0 });
        by[k].count++;
    }
    return {
        tone: part.resettingSoon.length ? "soon" : "out",
        label: at ? compactDuration(at - now) : "Out",
        at, providers, items
    };
}

/**
 * @typedef {LimitEntry & { usedPct?: number, durationMins?: number, kind?: string }} ApproachingEntry
 * @typedef {{ key: string, id: string, brand: string, tint: string, name: string, account: string, resetsAt: number, windowLabel: string, source: string, tone: "soon" | "out" | "near", usedPct: number, label: string }} CarouselLimit
 */

export const SHORT_WINDOW_MINS = 1440;
export const RESET_SOON_PILL_MS = 2 * 3600000;
const LONG_WINDOW_RE = /\b(?:week|weekly|month|monthly|7[- ]?day|30[- ]?day)\b/i;

/**
 * @param {ApproachingEntry | null | undefined} entry
 * @param {number} now
 * @param {number} [thresholdPct]
 * @returns {boolean}
 */
export function shouldPinLimit(entry, now, thresholdPct) {
    if (!entry || !entry.name) return false;
    const r = Number(entry.resetsAt || 0);
    if (r > 0 && r <= now) return false;
    const pct = Number(entry.usedPct || 0);
    if (pct >= 99.5) return true;
    const thresh = thresholdPct && thresholdPct > 0 ? thresholdPct : 80;
    if (pct < thresh) return false;
    const inMs = r > now ? r - now : Infinity;
    if (inMs <= RESET_SOON_PILL_MS) return true;
    const mins = Number(entry.durationMins || 0);
    if (mins > 0) return mins <= SHORT_WINDOW_MINS;
    const kind = String(entry.kind || "").toLowerCase();
    const label = String(entry.windowLabel || "");
    if (kind === "weekly" || kind === "monthly" || LONG_WINDOW_RE.test(label)) return false;
    return inMs <= SHORT_WINDOW_MINS * 60000;
}

/**
 * @param {LimitEntry[]} quotaExhausted
 * @param {ApproachingEntry[]} quotaApproaching
 * @param {LimitEntry[]} sessionLimited
 * @param {number} now
 * @param {number} soonMs
 * @param {number} [thresholdPct]
 * @returns {CarouselLimit[]}
 */
export function carouselLimits(quotaExhausted, quotaApproaching, sessionLimited, now, soonMs, thresholdPct) {
    const part = partitionLimits(quotaExhausted, sessionLimited, now, soonMs);
    /** @type {Record<string, boolean>} */
    const seen = {};
    /** @type {CarouselLimit[]} */
    const out = [];
    /** @param {LimitEntry} e @param {"soon" | "out"} tone */
    const take = (e, tone) => {
        const k = String(e.id || e.name).toLowerCase() + "|" + String(e.account || "").toLowerCase();
        if (seen[k]) return;
        seen[k] = true;
        const left = e.resetsAt > now ? compactDuration(e.resetsAt - now) : "";
        out.push({
            key: e.key, id: e.id, brand: e.brand, tint: e.tint, name: e.name, account: e.account,
            resetsAt: e.resetsAt, windowLabel: e.windowLabel, source: e.source,
            tone, usedPct: 100, label: left || "Out"
        });
    };
    for (const e of part.resettingSoon) take(e, "soon");
    for (const e of part.exhaustedLater) take(e, "out");
    /** @type {ApproachingEntry[]} */
    const nearList = [];
    for (const x of quotaApproaching || []) {
        if (!shouldPinLimit(x, now, thresholdPct)) continue;
        const k = String(x.id || x.name).toLowerCase() + "|" + String(x.account || "").toLowerCase();
        if (seen[k]) continue;
        seen[k] = true;
        nearList.push(x);
    }
    nearList.sort((a, b) => ((b.usedPct || 0) - (a.usedPct || 0)) || (((a.resetsAt || Infinity) - (b.resetsAt || Infinity))) || a.name.localeCompare(b.name));
    for (const x of nearList) {
        const left = x.resetsAt > now ? compactDuration(x.resetsAt - now) : "";
        const pct = Math.max(0, Math.min(100, Math.round(Number(x.usedPct || 0))));
        out.push({
            key: x.key || (String(x.id || x.name).toLowerCase() + "|near"),
            id: x.id || String(x.name).toLowerCase(),
            brand: x.brand || "",
            tint: x.tint || "",
            name: x.name,
            account: x.account || "",
            resetsAt: Number(x.resetsAt || 0),
            windowLabel: x.windowLabel || "",
            source: x.source || "quota",
            tone: "near",
            usedPct: pct,
            label: left || (pct ? pct + "%" : "Near")
        });
    }
    return out;
}

/**
 * @typedef {{ label: string, used: number, resetsAt: number, out: boolean, near: boolean }} CardWindowIn
 * @typedef {{ id: string, brand: string, name: string, windows: CardWindowIn[] }} CardAccountIn
 * @typedef {{ label: string, leftPct: number, left: number, tone: "out" | "near" | "", reset: string }} CardLine
 * @typedef {{ id: string, brand: string, name: string, tone: "out" | "near" | "", lines: CardLine[], worst: number }} CardGroup
 * @typedef {{ id: string, brand: string, name: string, tone: "out" | "near" | "", line: CardLine }} GlanceRow
 */

/**
 * The usage capsule's hover card: each account's windows (Session, Weekly)
 * with how much is left and when it resets, the most urgent account first
 * (one out before one near, sooner back first; then the least left), whole
 * accounts only, at most `maxLines` window lines; `more` is how many
 * accounts wait behind the click.
 * @param {CardAccountIn[]} accounts
 * @param {number} now
 * @param {number} maxLines
 * @returns {{ groups: CardGroup[], more: number }}
 */
export function usageCard(accounts, now, maxLines) {
    /** @param {CardWindowIn} w */
    const rank = w => w.out ? 0 : w.near ? 1 : 2;
    const scored = (accounts || []).filter(a => a && (a.windows || []).length).map((a, order) => {
        const lines = a.windows.map(w => {
            const used = Math.max(0, Math.min(1, Number(w.used) || 0));
            const at = Number(w.resetsAt) || 0;
            /** @type {CardLine} */
            const line = {
                label: String(w.label || "Quota"),
                left: 1 - used,
                leftPct: Math.round((1 - used) * 100),
                tone: w.out ? "out" : w.near ? "near" : "",
                reset: at > now ? compactDuration(at - now) : ""
            };
            return { line, rank: rank(w), left: 1 - used, at: at > now ? at : Infinity };
        });
        const worst = lines.reduce((m, x) => (x.rank < m.rank || (x.rank === m.rank && (x.rank === 0 ? x.at < m.at : x.left < m.left))) ? x : m, lines[0]);
        return { a, order, lines, worst };
    });
    scored.sort((x, y) => (x.worst.rank - y.worst.rank)
        || (x.worst.rank === 0 ? x.worst.at - y.worst.at : x.worst.left - y.worst.left)
        || (x.order - y.order));
    /** @type {CardGroup[]} */
    const groups = [];
    let used = 0;
    for (const s of scored) {
        if (groups.length && used + s.lines.length > maxLines) break;
        used += s.lines.length;
        groups.push({
            id: String(s.a.id || ""),
            brand: String(s.a.brand || ""),
            name: String(s.a.name || ""),
            tone: s.worst.line.tone,
            lines: s.lines.map(x => x.line),
            worst: s.lines.indexOf(s.worst)
        });
    }
    return { groups, more: scored.length - groups.length };
}

/**
 * The usage capsule's hover card, a glance: one row per account, its most
 * urgent window's number and when it resets, the most urgent account first.
 * The bars and every window are the Usage panel's; `more` waits behind the click.
 * @param {CardAccountIn[]} accounts
 * @param {number} now
 * @param {number} maxRows
 * @returns {{ rows: GlanceRow[], more: number }}
 */
export function usageGlance(accounts, now, maxRows) {
    const all = usageCard(accounts, now, Infinity).groups;
    const rows = all.slice(0, Math.max(1, maxRows)).map(g => ({ id: g.id, brand: g.brand, name: g.name, tone: g.tone, line: g.lines[g.worst] }));
    return { rows, more: all.length - rows.length };
}
