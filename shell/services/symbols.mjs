// @ts-check

/**
 * @typedef {{ ch: string, name: string, hay: string, code: string }} Symbol
 * @typedef {{ n: number, at: number }} Use
 * @typedef {Record<string, Use>} Usage
 * @typedef {{ ch: string, name: string, code: string, symbol: boolean }} Pick
 */

export const USAGE_CAP = 48;
export const RECENT_LIMIT = 8;
const WEEK_MS = 7 * 86400000;

/** @type {ReadonlyArray<[string, string, string]>} */
const TABLE = [
    ["—", "Em dash", "dash long mdash punctuation"],
    ["–", "En dash", "dash range ndash punctuation"],
    ["…", "Ellipsis", "dots three periods hellip punctuation"],
    ["·", "Middle dot", "interpunct separator bullet middot punctuation"],
    ["•", "Bullet", "dot list point punctuation"],
    ["©", "Copyright", "copy c circle legal"],
    ["™", "Trademark", "tm trade mark legal"],
    ["→", "Right arrow", "arrow right to rarr"],
    ["←", "Left arrow", "arrow left from larr"],
    ["↑", "Up arrow", "arrow up uarr"],
    ["↓", "Down arrow", "arrow down darr"],
    ["↔", "Left right arrow", "arrow both harr"],
    ["⇒", "Rightwards double arrow", "arrow implies double rarr then"],
    ["↵", "Return", "enter carriage return arrow"],
    ["±", "Plus minus", "plusminus math"],
    ["×", "Multiplication", "times multiply cross math"],
    ["÷", "Division", "divide obelus math"],
    ["≈", "Almost equal", "approximately approx math"],
    ["≠", "Not equal", "unequal ne math"],
    ["≤", "Less than or equal", "le leq math"],
    ["≥", "Greater than or equal", "ge geq math"],
    ["∞", "Infinity", "infinite math"],
    ["√", "Square root", "sqrt radical root math"],
    ["α", "Alpha", "greek letter"],
    ["β", "Beta", "greek letter"],
    ["λ", "Lambda", "greek letter"],
    ["π", "Pi", "greek letter math"],
    ["Δ", "Delta", "greek letter capital change"],
    ["Ω", "Omega", "greek letter capital ohm"],
    ["─", "Box horizontal", "box drawing line horizontal"],
    ["│", "Box vertical", "box drawing line vertical"],
    ["┌", "Box down and right", "box drawing corner top left"],
    ["┐", "Box down and left", "box drawing corner top right"],
    ["└", "Box up and right", "box drawing corner bottom left"],
    ["┘", "Box up and left", "box drawing corner bottom right"],
    ["├", "Box vertical and right", "box drawing tee left"],
    ["┤", "Box vertical and left", "box drawing tee right"]
];

/** @param {string} ch @returns {string} */
export function codeOf(ch) {
    const c = String(ch || "").codePointAt(0);
    return c === undefined ? "" : "U+" + c.toString(16).toUpperCase().padStart(4, "0");
}

/** @type {ReadonlyArray<Symbol>} */
export const SYMBOLS = Object.freeze(TABLE.map(([ch, name, words]) => Object.freeze({
    ch: ch, name: name, code: codeOf(ch), hay: (name + " " + words).toLowerCase()
})));

/** @param {string} query @returns {number | null} */
export function codepointQuery(query) {
    const m = /^\s*(u\+|0x)?([0-9a-f]{2,6})\s*$/i.exec(String(query || ""));
    if (!m) return null;
    const v = parseInt(m[2], 16);
    return v > 0 && v <= 0x10ffff && (v < 0xd800 || v > 0xdfff) ? v : null;
}

/** @param {string} query @returns {Symbol | null} */
export function anyCodepoint(query) {
    if (!/^\s*u\+/i.test(String(query || ""))) return null;
    const v = codepointQuery(query);
    if (v === null || v < 0x20 || (v >= 0x7f && v < 0xa0)) return null;
    const ch = String.fromCodePoint(v);
    return { ch: ch, name: codeOf(ch), code: codeOf(ch), hay: "" };
}

/** @param {string} query @param {number} [limit] @returns {Symbol[]} */
export function searchSymbols(query, limit) {
    const max = limit || SYMBOLS.length;
    const q = String(query || "").trim().toLowerCase();
    const cp = codepointQuery(q);
    if (cp !== null) {
        const hit = SYMBOLS.filter(s => s.ch.codePointAt(0) === cp);
        if (hit.length) return hit.slice(0, max);
        const raw = anyCodepoint(q);
        if (raw) return [raw];
    }
    const words = q.split(/\s+/).filter(w => w);
    if (!words.length) return [];
    return SYMBOLS.filter(s => words.every(w => s.hay.includes(w))).slice(0, max);
}

/** @param {string} ch @returns {Symbol | null} */
export function symbolOf(ch) { return SYMBOLS.find(s => s.ch === ch) || null; }

/** @param {unknown} text @returns {Usage} */
export function parseUsage(text) {
    try {
        const d = JSON.parse(String(text || ""));
        const src = d && typeof d === "object" ? (d.picks || d) : {};
        /** @type {Usage} */
        const out = {};
        for (const [ch, u] of Object.entries(src)) {
            if (!ch || ch.length > 16 || !u || typeof u !== "object") continue;
            const n = Number(/** @type {any} */ (u).n), at = Number(/** @type {any} */ (u).at);
            if (n > 0 && isFinite(n) && at > 0 && isFinite(at)) out[ch] = { n: Math.floor(n), at: at };
        }
        return out;
    } catch (e) {
        return {};
    }
}

/** @param {Use} u @param {number} now @returns {number} */
export function weight(u, now) { return u.n / (1 + Math.max(0, now - u.at) / WEEK_MS); }

/** @param {Usage} usage @param {string} ch @param {number} now @param {number} [cap] @returns {Usage} */
export function recordUse(usage, ch, now, cap) {
    if (!ch) return usage || {};
    /** @type {Usage} */
    const next = Object.assign({}, usage || {});
    const was = next[ch];
    next[ch] = { n: (was ? was.n : 0) + 1, at: now };
    const keys = Object.keys(next);
    const max = cap || USAGE_CAP;
    if (keys.length <= max) return next;
    keys.sort((a, b) => weight(next[b], now) - weight(next[a], now) || next[b].at - next[a].at);
    /** @type {Usage} */
    const kept = {};
    for (const k of keys.slice(0, max)) kept[k] = next[k];
    return kept;
}

/** @param {Usage} usage @param {number} now @param {number} [limit] @returns {string[]} */
export function recent(usage, now, limit) {
    return Object.keys(usage || {})
        .sort((a, b) => weight(usage[b], now) - weight(usage[a], now) || usage[b].at - usage[a].at)
        .slice(0, limit || RECENT_LIMIT);
}

/** @param {string} ch @param {{ name: string } | null} [emoji] @returns {Pick} */
export function pickOf(ch, emoji) {
    const code = codeOf(ch);
    const s = symbolOf(ch);
    if (s) return { ch: ch, name: s.name, code: code, symbol: true };
    if (emoji && emoji.name) return { ch: ch, name: emoji.name, code: code, symbol: false };
    const cp = String(ch || "").codePointAt(0) || 0;
    return { ch: ch, name: code, code: code, symbol: cp < 0x1f000 && !/\uFE0F/.test(ch) };
}
