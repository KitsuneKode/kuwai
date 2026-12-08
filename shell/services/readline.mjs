// @ts-check

/**
 * @typedef {{ handled: boolean, text: string, cursor: number }} ReadlineResult
 */

export const SHIFT = 0x02000000;
export const CTRL = 0x04000000;
export const ALT = 0x08000000;
export const META = 0x10000000;
const CHORD = SHIFT | CTRL | ALT | META;

/** @param {number | string} key @returns {string} */
function letterOf(key) {
    if (typeof key === "number") return key >= 0x41 && key <= 0x5a ? String.fromCharCode(key).toLowerCase() : "";
    return String(key || "").toLowerCase();
}

/** @param {number} n @param {number} len */
function clamp(n, len) { return Math.max(0, Math.min(len, Math.floor(Number(n) || 0))); }

/** @param {string} text @param {number} at @returns {number} */
export function wordStart(text, at) {
    let i = at;
    while (i > 0 && /\s/.test(text[i - 1])) i--;
    while (i > 0 && !/\s/.test(text[i - 1])) i--;
    return i;
}

/**
 * @param {number | string} key
 * @param {number} mods
 * @param {string} text
 * @param {number} cursorPos
 * @param {number} [selectionStart]
 * @param {number} [selectionEnd]
 * @returns {ReadlineResult}
 */
export function applyReadline(key, mods, text, cursorPos, selectionStart, selectionEnd) {
    const t = String(text || "");
    const len = t.length;
    const cursor = clamp(cursorPos, len);
    const pass = { handled: false, text: t, cursor: cursor };
    if (((Number(mods) || 0) & CHORD) !== CTRL || len === 0) return pass;
    const a = clamp(selectionStart === undefined ? cursor : selectionStart, len);
    const b = clamp(selectionEnd === undefined ? cursor : selectionEnd, len);
    const from = Math.min(a, b), to = Math.max(a, b);
    const selected = to > from;
    const cut = (/** @type {number} */ lo, /** @type {number} */ hi) => ({ handled: true, text: t.slice(0, lo) + t.slice(hi), cursor: lo });
    switch (letterOf(key)) {
    case "a": return selected || cursor > 0 ? { handled: true, text: t, cursor: 0 } : pass;
    case "e": return selected || cursor < len ? { handled: true, text: t, cursor: len } : pass;
    case "k": return selected ? cut(from, to) : cursor < len ? cut(cursor, len) : pass;
    case "u": return selected ? cut(from, to) : cursor > 0 ? cut(0, cursor) : pass;
    case "w": return selected ? cut(from, to) : cursor > 0 ? cut(wordStart(t, cursor), cursor) : pass;
    default: return pass;
    }
}
