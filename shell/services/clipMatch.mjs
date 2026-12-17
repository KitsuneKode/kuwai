// @ts-check

/**
 * @typedef {{ neg: boolean, mode: string, text: string, cased: boolean }} Term
 * @typedef {{ score: number, pos: number[] }} Match
 */

/**
 * @param {string} s
 * @returns {number}
 */
export function entropy(s) {
    const n = /** @type {Record<string, number>} */ ({});
    for (const c of s) n[c] = (n[c] || 0) + 1;
    let h = 0;
    for (const c in n) { const p = n[c] / s.length; h -= p * Math.log2(p); }
    return h;
}

/**
 * @param {string} t
 * @returns {boolean}
 */
export function looksSecret(t) {
    if (/\b(sk-(ant-|proj-)?[A-Za-z0-9_-]{20,}|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|glpat-[A-Za-z0-9_-]{20,}|xox[abpr]-[A-Za-z0-9-]{10,}|AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{35}|npm_[A-Za-z0-9]{30,}|hf_[A-Za-z0-9]{30,})\b/.test(t)) return true;
    if (/eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\./.test(t)) return true;
    if (/-----BEGIN [A-Z ]*PRIVATE KEY-----/.test(t)) return true;
    if (/^\S{24,200}$/.test(t) && !/^(https?:|file:|\/|~)/.test(t)
        && /[a-z]/.test(t) && /[A-Z]/.test(t) && /\d/.test(t) && entropy(t) > 4.0) return true;
    return false;
}

/**
 * @param {string} q
 * @returns {Term[]}
 */
export function terms(q) {
    return q.split(/\s+/).filter(t => t).map(t => {
        const o = { neg: false, mode: "fuzzy", text: t, cased: false };
        if (o.text.startsWith("!")) { o.neg = true; o.text = o.text.slice(1); o.mode = "exact"; }
        if (o.text.startsWith("'")) { o.mode = "exact"; o.text = o.text.slice(1); }
        if (o.text.startsWith("^")) { o.mode = "prefix"; o.text = o.text.slice(1); }
        if (o.text.endsWith("$") && o.text.length > 1) { o.mode = o.mode === "prefix" ? "equal" : "suffix"; o.text = o.text.slice(0, -1); }
        o.cased = /[A-Z]/.test(o.text);
        return o;
    }).filter(o => o.text);
}

/**
 * @param {string | undefined} c
 * @returns {boolean}
 */
export function isBoundary(c) { return c === undefined || /[\s\/\\_\-.:,;()\[\]{}"'@#=+|]/.test(c); }

/**
 * @param {string} needle
 * @param {string} hay
 * @returns {Match | null}
 */
export function fuzzy(needle, hay) {
    let i = 0, end = -1;
    for (let j = 0; j < hay.length && i < needle.length; j++) if (hay[j] === needle[i]) { i++; if (i === needle.length) end = j; }
    if (end < 0) return null;
    let start = end;
    for (let k = needle.length - 1, j = end; j >= 0; j--) if (hay[j] === needle[k]) { start = j; if (--k < 0) break; }
    const pos = [];
    let score = 0, run = 0, prev = -2;
    for (let k = 0, j = start; j <= end && k < needle.length; j++) {
        if (hay[j] !== needle[k]) continue;
        let s = 16;
        const atWord = isBoundary(hay[j - 1]) || (!!hay[j - 1] && /[a-z]/.test(hay[j - 1]) && /[A-Z]/.test(hay[j]));
        if (atWord) s += k === 0 ? 16 : 8;
        run = j === prev + 1 ? run + 1 : 0;
        s += run * 4;
        if (prev >= 0) s -= Math.min(8, j - prev - 1);
        score += s;
        pos.push(j);
        prev = j;
        k++;
    }
    return { score: score - Math.min(16, start) * 0.25, pos: pos };
}

/**
 * @param {Term[]} ts
 * @param {string} text
 * @returns {Match | null}
 */
export function match(ts, text) {
    if (!ts.length) return { score: 0, pos: [] };
    const lower = text.toLowerCase();
    let score = 0, pos = /** @type {number[]} */ ([]);
    for (const t of ts) {
        const hay = t.cased ? text : lower;
        const needle = t.cased ? t.text : t.text.toLowerCase();
        let m = null;
        if (t.mode === "fuzzy") m = fuzzy(needle, hay);
        else {
            const at = t.mode === "prefix" ? (hay.startsWith(needle) ? 0 : -1)
                     : t.mode === "suffix" ? (hay.endsWith(needle) ? hay.length - needle.length : -1)
                     : t.mode === "equal" ? (hay === needle ? 0 : -1)
                     : hay.indexOf(needle);
            if (at >= 0) m = { score: needle.length * 20 + (isBoundary(hay[at - 1]) ? 16 : 0), pos: [...Array(needle.length).keys()].map(x => x + at) };
        }
        if (t.neg) { if (m) return null; continue; }
        if (!m) return null;
        score += m.score;
        pos = pos.concat(m.pos);
    }
    return { score: score, pos: pos };
}

/**
 * @param {string} text
 * @param {number[] | null | undefined} pos
 * @param {string} color
 * @returns {string}
 */
export function marked(text, pos, color) {
    const esc = (/** @type {string} */ c) => c === "&" ? "&amp;" : c === "<" ? "&lt;" : c === ">" ? "&gt;" : c;
    if (!pos || !pos.length) return [...text].map(esc).join("");
    const set = new Set(pos);
    let out = "", open = false;
    for (let i = 0; i < text.length; i++) {
        const on = set.has(i);
        if (on && !open) { out += `<font color="${color}"><b>`; open = true; }
        if (!on && open) { out += "</b></font>"; open = false; }
        out += esc(text[i]);
    }
    return out + (open ? "</b></font>" : "");
}
