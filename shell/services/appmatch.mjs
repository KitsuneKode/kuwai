// @ts-check

/**
 * @typedef {{ id?: string, name?: string, startupClass?: string }} AppEntry
 * @typedef {{ id?: string, title?: string, tooltipTitle?: string }} TrayItem
 * @typedef {{ cls?: string, initialClass?: string }} AppWindow
 * @typedef {{ desktopEntry?: string, identity?: string, canRaise?: boolean }} MediaPlayer
 * @typedef {{ tray?: (TrayItem | null | undefined)[], windows?: (AppWindow | null | undefined)[], players?: (MediaPlayer | null | undefined)[] }} AppWorld
 */

/** @param {unknown} s @returns {string} */
export function norm(s) {
    return String(s || "").toLowerCase().replace(/[^a-z0-9]/g, "");
}

/** @param {AppEntry | null | undefined} entry @returns {string[]} */
export function entryKeys(entry) {
    const e = entry || {};
    const id = String(e.id || "").replace(/\.desktop$/i, "");
    const keys = [id, id.split(".").pop(), e.name, e.startupClass].map(norm).filter(k => k.length > 1);
    return Array.from(new Set(keys));
}

/**
 * @template {AppEntry} E
 * @param {string} name @param {E[]} entries @returns {E | null}
 */
export function entryNamed(name, entries) {
    const said = String(name || "").trim();
    for (const want of [said, said.replace(/\s+(desktop|app|client|browser)$/i, "")].map(norm)) {
        if (want.length < 2) continue;
        const hit = entries.find(e => entryKeys(e).indexOf(want) >= 0);
        if (hit) return hit;
    }
    return null;
}

/** @param {TrayItem | null | undefined} item @returns {string[]} */
export function trayKeys(item) {
    const i = item || {};
    const id = String(i.id || "").replace(/[_-]?status[_-]?icon(?:[_-]?\d+)?$/i, "").replace(/[_-]?(?:tray|indicator|applet)(?:[_-]?\d+)?$/i, "");
    return Array.from(new Set([id, i.title, i.tooltipTitle].map(norm).filter(k => k.length > 1)));
}

/** @param {string[]} keys @param {string[]} others @returns {boolean} */
function hits(keys, others) {
    return others.some(k => keys.indexOf(k) >= 0);
}

/** @param {AppEntry | null | undefined} entry @param {(TrayItem | null | undefined)[] | null | undefined} items @returns {TrayItem | null} */
export function trayFor(entry, items) {
    const keys = entryKeys(entry);
    if (!keys.length) return null;
    return (items || []).find(i => i && hits(keys, trayKeys(i))) || null;
}

/** @param {AppEntry | null | undefined} entry @param {(AppWindow | null | undefined)[] | null | undefined} windows @returns {AppWindow | null} */
export function windowFor(entry, windows) {
    const keys = entryKeys(entry);
    if (!keys.length) return null;
    return (windows || []).find(w => w && hits(keys, [norm(w.cls), norm(w.initialClass)].filter(k => k.length > 1))) || null;
}

/** @param {AppEntry | null | undefined} entry @param {(MediaPlayer | null | undefined)[] | null | undefined} players @returns {MediaPlayer | null} */
export function playerFor(entry, players) {
    const keys = entryKeys(entry);
    if (!keys.length) return null;
    return (players || []).find(p => p && hits(keys, [norm(p.desktopEntry), norm(p.identity)].filter(k => k.length > 1))) || null;
}

/**
 * @param {AppEntry | null | undefined} entry
 * @param {AppWorld | null | undefined} world
 * @returns {{ how: "launch" } | { how: "focus", window: AppWindow } | { how: "tray", item: TrayItem } | { how: "raise", player: MediaPlayer }}
 */
export function bringBack(entry, world) {
    const w = world || {};
    if (entryKeys(entry).includes("obsidian")) {
        const notes = w.windows?.find(win => win && [win.cls, win.initialClass].some(c => /^(md\.obsidian\.)?obsidian$/i.test(c || "")));
        if (notes) return { how: "focus", window: notes };
    }
    const tray = trayFor(entry, w.tray);
    const player = playerFor(entry, w.players);
    if (!tray && !player) return { how: "launch" };
    const win = windowFor(entry, w.windows);
    if (win) return tray ? { how: "focus", window: win } : { how: "launch" };
    if (tray) return { how: "tray", item: tray };
    if (player && player.canRaise) return { how: "raise", player: player };
    return { how: "launch" };
}

/**
 * @typedef {"exact" | "prefix" | "boundary" | "acronym" | "substring" | "fuzzy" | "secondary"} MatchTier
 * @typedef {{ score: number, pos: number[], tier: MatchTier }} MatchScore
 */

/** @param {string} ch @returns {boolean} */
function isSep(ch) {
    return !ch || /[\s\/\\_\-.:,;()\[\]{}"'@#=+|]/.test(ch);
}

/**
 * @param {string} raw
 * @returns {{ start: number, text: string }[]}
 */
function splitWords(raw) {
    /** @type {{ start: number, text: string }[]} */
    const words = [];
    let i = 0;
    while (i < raw.length) {
        while (i < raw.length && isSep(raw[i])) i++;
        if (i >= raw.length) break;
        const start = i;
        i++;
        while (i < raw.length && !isSep(raw[i])) {
            if (/[a-z]/.test(raw[i - 1]) && /[A-Z]/.test(raw[i])) break;
            i++;
        }
        words.push({ start: start, text: raw.slice(start, i).toLowerCase() });
    }
    return words;
}

/**
 * @param {string} q
 * @param {string} raw
 * @returns {{ pos: number[], startsFirst: boolean, usedAll: boolean, skipped: number } | null}
 */
function matchAcronym(q, raw) {
    if (q.length < 2) return null;
    const words = splitWords(raw);
    if (words.length < 2) return null;
    const maxW = Math.min(words.length, 16);
    const missed = new Set();
    /**
     * @param {number} qi
     * @param {number} wi
     * @param {number} usedWords
     * @param {number} firstWord
     * @param {number[]} acc
     * @returns {{ pos: number[], firstWord: number, lastWord: number, usedWords: number } | null}
     */
    function search(qi, wi, usedWords, firstWord, acc) {
        if (qi === q.length) {
            if (usedWords < 2) return null;
            return { pos: acc, firstWord: firstWord, lastWord: wi - 1, usedWords: usedWords };
        }
        if (wi >= maxW) return null;
        const key = (qi * 16 + wi) * 3 + Math.min(usedWords, 2);
        if (missed.has(key)) return null;
        const w = words[wi];
        if (w.text.charAt(0) === q.charAt(qi)) {
            let maxTake = 0;
            while (maxTake < w.text.length && qi + maxTake < q.length && w.text.charAt(maxTake) === q.charAt(qi + maxTake)) {
                maxTake++;
            }
            for (let take = 1; take <= maxTake; take++) {
                const next = acc.slice();
                for (let k = 0; k < take; k++) next.push(w.start + k);
                const hit = search(qi + take, wi + 1, usedWords + 1, firstWord < 0 ? wi : firstWord, next);
                if (hit) return hit;
            }
        }
        const skipped = search(qi, wi + 1, usedWords, firstWord, acc);
        if (!skipped) missed.add(key);
        return skipped;
    }
    const hit = search(0, 0, 0, -1, []);
    if (!hit) return null;
    const span = hit.lastWord - hit.firstWord + 1;
    return {
        pos: hit.pos,
        startsFirst: hit.firstWord === 0,
        usedAll: hit.usedWords === words.length,
        skipped: Math.max(0, span - hit.usedWords)
    };
}

/**
 * @param {string} q
 * @param {string} raw
 * @returns {{ score: number, pos: number[] } | null}
 */
function fuzzySubseq(q, raw) {
    const n = raw.toLowerCase();
    let i = 0, end = -1;
    for (let j = 0; j < n.length && i < q.length; j++) {
        if (n[j] === q[i]) {
            i++;
            if (i === q.length) end = j;
        }
    }
    if (end < 0) return null;
    let start = end;
    for (let k = q.length - 1, j = end; j >= 0; j--) {
        if (n[j] === q[k]) {
            start = j;
            if (--k < 0) break;
        }
    }
    /** @type {number[]} */
    const pos = [];
    let rawScore = 0, run = 0, prev = -2;
    for (let k = 0, j = start; j <= end && k < q.length; j++) {
        if (n[j] !== q[k]) continue;
        let s = 12;
        const atWord = isSep(raw[j - 1]) || (j > 0 && /[a-z]/.test(raw[j - 1]) && /[A-Z]/.test(raw[j]));
        if (atWord) s += k === 0 ? 10 : 6;
        run = j === prev + 1 ? run + 1 : 0;
        s += Math.min(12, run * 3);
        if (prev >= 0) s -= Math.min(8, j - prev - 1);
        rawScore += s;
        pos.push(j);
        prev = j;
        k++;
    }
    const density = q.length / Math.max(1, end - start + 1);
    const scaled = Math.max(60, Math.min(230, Math.round(70 + rawScore * 0.45 + density * 60 - Math.min(20, start))));
    return { score: scaled, pos: pos };
}

/**
 * @param {string} needle
 * @param {string} text
 * @returns {MatchScore | null}
 */
export function scoreText(needle, text) {
    const q = String(needle || "").trim().toLowerCase();
    const raw = String(text || "");
    const n = raw.toLowerCase();
    if (!q || !n) return null;
    if (n === q) {
        /** @type {number[]} */
        const pos = [];
        for (let k = 0; k < q.length; k++) pos.push(k);
        return { score: 1000, pos: pos, tier: "exact" };
    }
    if (n.indexOf(q) === 0) {
        /** @type {number[]} */
        const pos = [];
        for (let k = 0; k < q.length; k++) pos.push(k);
        return { score: 800 + Math.round(40 * (q.length / Math.max(1, n.length))), pos: pos, tier: "prefix" };
    }
    let from = 1;
    while (from <= n.length - q.length) {
        const at = n.indexOf(q, from);
        if (at < 0) break;
        const boundary = isSep(raw[at - 1]) || (/[a-z]/.test(raw[at - 1]) && /[A-Z]/.test(raw[at]));
        if (boundary) {
            /** @type {number[]} */
            const pos = [];
            for (let k = 0; k < q.length; k++) pos.push(at + k);
            return {
                score: 620 + Math.max(0, 30 - at) + Math.round(20 * (q.length / Math.max(1, n.length))),
                pos: pos,
                tier: "boundary"
            };
        }
        from = at + 1;
    }
    if (/^[\x00-\x7f]*$/.test(raw)) {
        let at = 0;
        for (let i = 0; i < q.length; i++) {
            const next = n.indexOf(q.charAt(i), at);
            if (next < 0) return null;
            at = next + 1;
        }
    }
    const acro = matchAcronym(q, raw);
    if (acro) {
        return {
            score: 480 + (acro.startsFirst ? 30 : 0) + (acro.usedAll ? 20 : 0) - Math.min(20, acro.skipped * 5),
            pos: acro.pos,
            tier: "acronym"
        };
    }
    const subAt = n.indexOf(q);
    if (subAt > 0) {
        /** @type {number[]} */
        const pos = [];
        for (let k = 0; k < q.length; k++) pos.push(subAt + k);
        return {
            score: 320 + Math.max(0, 30 - subAt) + Math.round(20 * (q.length / Math.max(1, n.length))),
            pos: pos,
            tier: "substring"
        };
    }
    const fz = fuzzySubseq(q, raw);
    if (fz) return { score: fz.score, pos: fz.pos, tier: "fuzzy" };
    return null;
}

let secondaryNeedle = "";
let wordStart = /^$/;

/**
 * @param {string} needle
 * @param {string} name
 * @param {(string | null | undefined)[]} [others]
 * @returns {MatchScore | null}
 */
export function scoreMatch(needle, name, others) {
    const q = String(needle || "").trim().toLowerCase();
    if (!q) return null;
    const primary = scoreText(q, name);
    let best = primary;
    if (best && best.score >= 280) return best;
    if (secondaryNeedle !== q) {
        const escaped = q.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
        wordStart = new RegExp("(^|[\\s\\-_.,;/])" + escaped);
        secondaryNeedle = q;
    }
    for (const f of others || []) {
        const t = String(f || "").toLowerCase();
        if (!t) continue;
        if (t === q) {
            if (!best || best.score < 280) best = { score: 280, pos: [], tier: "secondary" };
            continue;
        }
        if (wordStart.test(t)) {
            if (!best || best.score < 240) best = { score: 240, pos: [], tier: "secondary" };
        }
    }
    return best;
}

/**
 * @param {number} baseScore
 * @param {number} frecency
 * @param {number} [maxBonus]
 * @returns {number}
 */
export function blendFrecency(baseScore, frecency, maxBonus) {
    const f = Math.max(0, Number(frecency) || 0);
    const cap = maxBonus && maxBonus > 0 ? maxBonus : 75;
    if (f <= 0) return baseScore;
    const bonus = Math.min(cap, Math.round(Math.log(1 + f) / Math.LN2 * 22));
    return baseScore + bonus;
}
