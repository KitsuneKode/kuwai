// What the Usage panel says beyond "N % left": whether a limit will run out
// before it resets at the rate it has been spent, and how old a reading is.
//
// Plain ES for Qt's engine (no lookbehind, no spread, no named groups), typed
// with JSDoc and checked by tsc (tsconfig.check.json). Quickshell reloads on
// QML changes only: after changing this file, save a QML file too.
// @ts-check

/** A usage window as kuwai-usage reports it. @typedef {{ used: number, resetsAt?: number, durationMins?: number, id?: string, kind?: string, label?: string }} UsageWindow */

const MIN = 60000;

/**
 * The share of the window's time already gone (0–1), or -1 when its length or
 * its reset isn't known.
 * @param {UsageWindow} w @param {number} now
 */
export function elapsed(w, now) {
    if (!w || !w.resetsAt || !w.durationMins) return -1;
    const len = w.durationMins * MIN;
    return Math.max(0, Math.min(1, (len - (w.resetsAt - now)) / len));
}

/**
 * Will this limit be spent before it resets, at the average rate so far?
 * null when it won't, when it is already spent, or when there is too little
 * to judge by: the window has barely started (under 10 % of it, or under ten
 * minutes), or almost nothing is used (under 5 %). A burst in the first
 * minutes of a week is not a forecast.
 *
 * Returns how long until it is spent, and how long before the reset that is.
 * Only said when the gap is worth acting on: at least 5 % of the window (15
 * minutes of a 5-hour session, 8 hours of a week).
 * @param {UsageWindow} w @param {number} now
 * @returns {{ inMs: number, earlyMs: number } | null}
 */
export function runsOut(w, now) {
    const e = elapsed(w, now);
    if (e < 0 || !w.resetsAt || !w.durationMins) return null;
    const used = Math.max(0, Math.min(100, Number(w.used) || 0));
    if (used >= 100 || used < 5) return null;
    const len = w.durationMins * MIN, gone = e * len;
    if (e < 0.1 || gone < 10 * MIN) return null;
    const inMs = (100 - used) / (used / gone);
    const earlyMs = w.resetsAt - (now + inMs);
    return earlyMs >= len * 0.05 ? { inMs: inMs, earlyMs: earlyMs } : null;
}

/** "42m", "3h 5m", "2d 4h", "5h": the two largest units, a zero second one left out. @param {number} ms */
export function span(ms) {
    const m = Math.max(0, Math.floor(ms / MIN));
    const d = Math.floor(m / 1440), h = Math.floor(m % 1440 / 60), mm = m % 60;
    return d > 0 ? d + "d" + (h ? " " + h + "h" : "") : h > 0 ? h + "h" + (mm ? " " + mm + "m" : "") : mm + "m";
}

/**
 * How old a reading is, and whether to say so. Checked in the last half hour:
 * fresh, nothing said. Older: `stale`, its age is shown quietly (T3 Code asks
 * some providers under once an hour, so this is ordinary). Over three hours,
 * or the last view kept from a closed T3 Code ("t3-cached"): `old`, shown as a
 * caution, because the numbers may no longer be true.
 * @param {number | undefined | null} checkedAt @param {number} now @param {string} [source]
 * @returns {{ known: boolean, stale: boolean, old: boolean, age: string }}
 */
export function freshness(checkedAt, now, source) {
    const cached = source === "t3-cached";
    if (!checkedAt) return { known: false, stale: cached, old: cached, age: "" };
    const ms = Math.max(0, now - checkedAt);
    return { known: true, stale: ms > 30 * MIN || cached, old: ms > 180 * MIN || cached, age: ms < MIN ? "just now" : span(ms) + " ago" };
}

/** Where the numbers come from, in words. @param {string} source */
export function sourceName(source) {
    return source === "direct" ? "providers" : source === "t3" ? "T3 Code" : source === "t3-cached" ? "T3 Code (closed: its last reading)"
        : source === "kittymux" ? "kittymux" : "";
}

const HOUR = 60 * MIN, DAY = 24 * HOUR;

/** @param {number} used @param {boolean} [fraction] */
export function usedPct(used, fraction = false) {
    return Math.max(0, Math.min(100, (Number(used) || 0) * (fraction ? 100 : 1)));
}

/** @param {UsageWindow} w */
export function leftPct(w) { return 100 - usedPct(w.used); }

/** @param {UsageWindow} w */
function lengthMs(w) {
    return w.durationMins && Number.isFinite(w.durationMins) && w.durationMins > 0 ? w.durationMins * MIN : 0;
}

export function isBonus(id = "") { return String(id).startsWith("bonus:"); }
function creditPool(id = "") { return id === "kiro:monthly" || isBonus(id); }

/** @param {UsageWindow} w @param {number} now */
export function unstarted(w, now) {
    if (creditPool(w.id)) return false;
    const len = lengthMs(w);
    return len > 0 && !!w.resetsAt && usedPct(w.used) < 0.5 && len - (w.resetsAt - now) <= Math.max(0.02 * len, 30 * MIN);
}

/** @param {UsageWindow} w */
export function isLong(w) {
    const len = lengthMs(w);
    return len ? len >= 2 * DAY : w.kind === "weekly" || w.kind === "monthly";
}

/** @param {UsageWindow} w */
export function horizon(w) { return Math.max(DAY, Math.min(3 * DAY, 0.12 * lengthMs(w))); }

/** @param {UsageWindow} w */
export function period(w) {
    return (lengthMs(w) ? lengthMs(w) > 14 * DAY : w.kind === "monthly") ? "monthly" : "weekly";
}

/** @param {UsageWindow} w */
export function poolOf(w) {
    const label = w.label || "";
    if (creditPool(w.id)) return label || "Bonus";
    if (/fable/i.test(label) || /seven_day_fable/i.test(w.id || "")) return "Fable";
    if (/claude\s*(and|&)\s*gpt/i.test(label)) return "Claude & GPT";
    const i = label.indexOf(" · ");
    if (i > 0) return label.slice(0, i);
    return /models?\b/i.test(label) ? label : "";
}

/** @param {UsageWindow[]} ws */
function longest(ws) {
    const size = (/** @type {UsageWindow} */ w) => lengthMs(w) || (w.kind === "monthly" ? 30 : 7) * DAY;
    return ws.filter(isLong).sort((a, b) => size(b) - size(a))[0] || null;
}

/** @param {UsageWindow[]} ws */
export function accountWindows(ws) {
    if (ws[0] && creditPool(ws[0].id))
        return [ws.find(w => usedPct(w.used) < 99.5) || ws[0]];
    const limits = ws.filter(w => !poolOf(w));
    if (limits.length) return limits;
    const w = longest(ws);
    return w ? ws.filter(other => poolOf(other) === poolOf(w)) : ws;
}

/** @param {UsageWindow[]} ws */
export function longOf(ws) { return longest(accountWindows(ws)); }

/** @param {UsageWindow[]} ws @param {number} now */
export function blockedFor(ws, now) {
    let wait = 0;
    for (const w of accountWindows(ws)) {
        if (usedPct(w.used) < 99.5) continue;
        if (!w.resetsAt || !Number.isFinite(w.resetsAt)) return Infinity;
        wait = Math.max(wait, w.resetsAt - now);
    }
    return wait;
}

/** @param {UsageWindow} w @param {number} now @param {number} blockedMs */
function projection(w, now, blockedMs) {
    const inMs = (w.resetsAt || 0) - now;
    if (!isLong(w) || !Number.isFinite(inMs) || inMs <= 0 || unstarted(w, now)) return null;
    const left = leftPct(w), usableMs = Math.max(0, inMs - blockedMs);
    const gone = lengthMs(w) - inMs;
    const rate = gone >= 10 * MIN ? usedPct(w.used) / gone : 0;
    return { left, inMs, usableMs, lapse: Math.max(0, left - rate * usableMs) };
}

/** @param {UsageWindow} w @param {number} now @param {number} [blockedMs] */
export function lapse(w, now, blockedMs = 0) {
    const p = projection(w, now, blockedMs);
    return p && p.inMs <= horizon(w) && p.usableMs >= HOUR && p.left >= 30 && p.lapse >= 30 ? p : null;
}

/** @param {UsageWindow[]} ws @param {number} now */
export function expiring(ws, now) {
    const w = longOf(ws);
    return w ? lapse(w, now, blockedFor(ws, now)) : null;
}

/** @typedef {{ key: string, windows: UsageWindow[] }} UsageAccount */

/** @param {UsageAccount[]} accounts @param {number} now */
export function activeOf(accounts, now) {
    let key = "", start = -Infinity, spent = true;
    for (const a of accounts) {
        for (const w of accountWindows(a.windows)) {
            const len = lengthMs(w);
            if (!len || len >= DAY || !w.resetsAt || w.resetsAt <= now || usedPct(w.used) < 1) continue;
            const since = w.resetsAt - len, out = usedPct(w.used) >= 99.5;
            if (since > now || (spent !== out ? out : since <= start)) continue;
            key = a.key;
            start = since;
            spent = out;
        }
    }
    return key;
}

/** @param {UsageAccount[]} accounts @param {number} now */
export function useFirst(accounts, now) {
    const active = activeOf(accounts, now);
    let open = 0, activeReset = 0;
    const candidates = [];
    for (const a of accounts) {
        const w = longOf(a.windows);
        if (!w || !w.resetsAt || w.resetsAt <= now) continue;
        if (a.key === active) activeReset = w.resetsAt;
        if (blockedFor(a.windows, now) > 0) continue;
        open++;
        const p = projection(w, now, 0);
        if (p && p.left >= 10 && p.lapse >= 10) candidates.push({ key: a.key, len: lengthMs(w), p });
    }
    if (open < 2 || !candidates.length) return null;
    candidates.sort((a, b) => a.p.inMs - b.p.inMs);
    const first = candidates[0], band = Math.max(6 * HOUR, 0.05 * first.len);
    const pick = candidates.reduce((best, c) => c.p.inMs - first.p.inMs <= band && c.p.lapse > best.p.lapse ? c : best);
    const aheadMs = active ? activeReset - now - pick.p.inMs : 0;
    if (pick.key === active || (active && aheadMs < Math.max(DAY, 0.15 * pick.len))) return null;
    return { key: pick.key, left: pick.p.left, inMs: pick.p.inMs, lapse: pick.p.lapse, aheadMs, active };
}
