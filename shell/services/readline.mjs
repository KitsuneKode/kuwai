// @ts-check

/**
 * @typedef {{ handled: boolean, text: string, cursor: number }} ReadlineResult
 * @typedef {{ secret?: boolean, multiline?: boolean, selectAll?: boolean }} ReadlineOptions
 * @typedef {{ secret?: boolean, multiline?: boolean, home?: boolean }} HandleKeyOptions
 */

export const SHIFT = 0x02000000;
export const CTRL = 0x04000000;
export const ALT = 0x08000000;
export const META = 0x10000000;
export const KEY_BACKSPACE = 0x01000003;
export const KEY_DELETE = 0x01000007;
const KEY_INSERT = 0x01000006;
const CHORD = SHIFT | CTRL | ALT | META;
const SPACE = /\s/;
const ASCII_WORD = /[A-Za-z0-9_]/;

/** @param {number | string} key @returns {string} */
function nameOf(key) {
    if (typeof key === "number") {
        if (key === KEY_BACKSPACE) return "backspace";
        if (key === KEY_DELETE) return "delete";
        return key >= 0x41 && key <= 0x5a ? String.fromCharCode(key).toLowerCase() : "";
    }
    return String(key || "").toLowerCase();
}

/** @param {number} n @param {number} len */
function clamp(n, len) { return Math.max(0, Math.min(len, Math.floor(Number(n) || 0))); }

/** @param {string} c @returns {boolean} */
function wordy(c) {
    if (ASCII_WORD.test(c) || c.toLowerCase() !== c.toUpperCase()) return true;
    const code = c.charCodeAt(0);
    if (code < 0x300 || (code >= 0xD800 && code <= 0xDFFF)) return false;
    return !(code >= 0x2000 && code <= 0x2BFF) && !(code >= 0x3000 && code <= 0x303F) && !(code >= 0xFE30 && code <= 0xFE4F) && !(code >= 0xFF00 && code <= 0xFF0F);
}

/** @param {string} c @returns {number} */
function kindOf(c) { return SPACE.test(c) ? 0 : wordy(c) ? 1 : 2; }

/** @param {string} c @param {boolean} multiline */
function blank(c, multiline) { return SPACE.test(c) && !(multiline && c === "\n"); }

/** @param {string} text @param {number} at @param {boolean} [multiline] @returns {number} */
export function wordStart(text, at, multiline) {
    const ml = !!multiline;
    let i = clamp(at, text.length);
    if (ml && text[i - 1] === "\n") return i - 1;
    while (i > 0 && blank(text[i - 1], ml)) i--;
    if (i === 0 || text[i - 1] === "\n") return i;
    const kind = kindOf(text[i - 1]);
    while (i > 0 && kindOf(text[i - 1]) === kind) i--;
    return i;
}

/** @param {string} text @param {number} at @param {boolean} [multiline] @returns {number} */
export function wordEnd(text, at, multiline) {
    const ml = !!multiline;
    const len = text.length;
    let i = clamp(at, len);
    if (ml && text[i] === "\n") return i + 1;
    while (i < len && blank(text[i], ml)) i++;
    if (i === len || text[i] === "\n") return i;
    const kind = kindOf(text[i]);
    while (i < len && kindOf(text[i]) === kind) i++;
    return i;
}

/** @param {string} text @param {number} at @param {boolean} [multiline] @returns {number} */
export function spaceWordStart(text, at, multiline) {
    const ml = !!multiline;
    let i = clamp(at, text.length);
    if (ml && text[i - 1] === "\n") return i - 1;
    while (i > 0 && blank(text[i - 1], ml)) i--;
    while (i > 0 && !SPACE.test(text[i - 1])) i--;
    return i;
}

/** @param {string} text @param {number} at @returns {number} */
export function lineStart(text, at) { return text.lastIndexOf("\n", clamp(at, text.length) - 1) + 1; }

/** @param {string} text @param {number} at @returns {number} */
export function lineEnd(text, at) {
    const i = text.indexOf("\n", clamp(at, text.length));
    return i < 0 ? text.length : i;
}

/**
 * @param {number | string} key
 * @param {number} mods
 * @param {string} text
 * @param {number} cursorPos
 * @param {number} [selectionStart]
 * @param {number} [selectionEnd]
 * @param {ReadlineOptions} [opts]
 * @returns {ReadlineResult}
 */
export function applyReadline(key, mods, text, cursorPos, selectionStart, selectionEnd, opts) {
    const t = String(text || "");
    const len = t.length;
    const cursor = clamp(cursorPos, len);
    const pass = { handled: false, text: t, cursor: cursor };
    const o = opts || {};
    const chord = (Number(mods) || 0) & CHORD;
    const name = nameOf(key);
    const erase = name === "backspace" || name === "delete";
    if (len === 0 || !(chord === CTRL || (erase && chord === ALT))) return pass;
    const ml = !!o.multiline;
    const a = clamp(selectionStart === undefined ? cursor : selectionStart, len);
    const b = clamp(selectionEnd === undefined ? cursor : selectionEnd, len);
    const from = Math.min(a, b), to = Math.max(a, b);
    const selected = to > from;
    const cut = (/** @type {number} */ lo, /** @type {number} */ hi) => hi > lo ? { handled: true, text: t.slice(0, lo) + t.slice(hi), cursor: lo } : pass;
    const head = ml ? lineStart(t, cursor) : 0;
    const tail = ml ? lineEnd(t, cursor) : len;
    const kills = name === "k" || name === "u" || name === "w" || erase;
    if (kills && o.secret && !selected)
        return name === "delete" || name === "k" ? cut(cursor, len) : cut(0, cursor);
    if (kills && selected) return cut(from, to);
    switch (name) {
    case "a": return o.selectAll ? pass : selected || cursor > head ? { handled: true, text: t, cursor: head } : pass;
    case "e": return selected || cursor < tail ? { handled: true, text: t, cursor: tail } : pass;
    case "k": return cursor < tail ? cut(cursor, tail) : ml && cursor < len ? cut(cursor, cursor + 1) : pass;
    case "u": return cut(head, cursor);
    case "w": return cut(spaceWordStart(t, cursor, ml), cursor);
    case "backspace": return cut(wordStart(t, cursor, ml), cursor);
    case "delete": return cut(cursor, wordEnd(t, cursor, ml));
    default: return pass;
    }
}

/**
 * @param {any} input
 * @param {any} event
 * @param {HandleKeyOptions} [opts]
 * @returns {boolean}
 */
export function handleKey(input, event, opts) {
    if (!input || !event || event.accepted || input.readOnly || input.inputMethodComposing) return false;
    const o = opts || {};
    const chord = event.modifiers & CHORD;
    if (!(chord & (CTRL | ALT)) && !(chord === SHIFT && event.key === KEY_DELETE)) return false;
    const secret = o.secret === undefined ? (Number(input.echoMode) || 0) !== 0 : !!o.secret;
    const control = chord === CTRL || chord === (CTRL | SHIFT);
    const protectedShortcut = control && (event.key === KEY_INSERT || ["c", "x", "y", "z"].includes(nameOf(event.key)));
    if (secret && (protectedShortcut || chord === SHIFT && event.key === KEY_DELETE)) {
        event.accepted = true;
        return true;
    }
    if (chord !== CTRL && chord !== ALT) return false;
    const len = Math.max(0, Number(input.length) || 0);
    const text = typeof input.getText === "function" ? String(input.getText(0, len)) : String(input.text || "");
    const multiline = o.multiline === undefined ? input.lineCount !== undefined : !!o.multiline;
    const r = applyReadline(event.key, event.modifiers, text, input.cursorPosition, input.selectionStart, input.selectionEnd,
        { secret: secret, multiline: multiline, selectAll: !o.home });
    if (!r.handled) return false;
    const removed = text.length - r.text.length;
    if (removed > 0) {
        if (secret) input.text = r.text;
        else {
            if (!multiline) input.cursorPosition = r.cursor;
            input.remove(r.cursor, r.cursor + removed);
        }
    } else if (typeof input.deselect === "function") input.deselect();
    input.cursorPosition = r.cursor;
    event.accepted = true;
    return true;
}
