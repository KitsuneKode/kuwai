export const GAP_MS = 160;
export const REPEAT_MS = 1500;
export const MOST = 8;
export const LONGEST = 400;

function plainLong(text) {
    return String(text ?? "").replace(/<[^>]*>/g, "").replace(/[\u0000-\u001f\u007f\ue000-\uf8ff\u200b-\u200f\u202a-\u202e\u2066-\u2069\u{f0000}-\u{ffffd}]+/gu, " ").replace(/\s+/g, " ").trim();
}

export function plain(text) {
    const s = plainLong(text);
    return s.length > LONGEST ? s.slice(0, LONGEST - 1).replace(/\s+$/, "") + "…" : s;
}

export function fresh() { return { waiting: [], said: [], lastAt: -Infinity }; }

function keep(state, waiting) { return Object.assign({}, state, { waiting }); }

export function push(state, now, ask) {
    const text = plain(ask.text), key = String(ask.key || "");
    const others = state.waiting.filter(w => !key || w.key !== key);
    if (!text) return keep(state, others);
    const last = state.said.find(entry => entry.key === key), again = !!ask.again || state.waiting.some(w => !!key && w.key === key && w.again);
    if (!again && last && last.text === text && now - last.at < REPEAT_MS) return keep(state, others);
    if (!key && others.some(w => w.text === text)) return state;
    return keep(state, [...others, { key, text, again, at: now + Math.max(0, ask.wait || 0) }].slice(-MOST));
}

export function take(state, now) {
    if (now - state.lastAt < GAP_MS) return { state, text: "" };
    const next = state.waiting.filter(w => w.at <= now).sort((a, b) => a.at - b.at)[0];
    if (!next) return { state, text: "" };
    const said = state.said.filter(entry => entry.key !== next.key && now - entry.at < REPEAT_MS);
    said.push({ key: next.key, text: next.text, at: now });
    return {
        state: { waiting: state.waiting.filter(w => w !== next), said, lastAt: now },
        text: next.text,
    };
}

export function due(state, now) {
    if (!state.waiting.length) return -1;
    return Math.max(1, Math.min(...state.waiting.map(w => w.at)) - now, state.lastAt + GAP_MS - now);
}

export function allowed(ask, locked) { return !locked || ask.lock === true; }
export function drop(state, prefix) { return keep(state, prefix ? state.waiting.filter(w => !w.key.startsWith(prefix)) : []); }

export function results(n, one = "result", many = "") {
    return n === 0 ? "No " + (many || one + "s") : n + " " + (n === 1 ? one : many || one + "s");
}

export function sentence(parts) {
    return parts.map(plain).filter(Boolean).map((p, i, all) => i < all.length - 1 && !/[.!?…:,]$/.test(p) ? p + "." : p).join(" ");
}

export function readable(markdown) {
    return String(markdown || "").split("\n").filter(l => !/^\s*(```|~~~)/.test(l) && !/^\s*\|?[-:| ]{3,}\|?\s*$/.test(l))
        .map(l => l.replace(/^\s*\|(.*)\|\s*$/, (_, row) => row.split("|").map(c => c.trim()).filter(Boolean).join(", "))
            .replace(/!?\[([^\]]*)\]\([^)]*\)/g, "$1").replace(/^\s{0,8}(#{1,6}|>|[-*+])\s+/, "").replace(/(\*\*|__|`)/g, "").trim())
        .filter(Boolean).map(l => /[.!?…:;,]$/.test(l) ? l : l + ".").join(" ");
}

export function split(text, most = MOST - 1) {
    const out = [];
    let left = plainLong(text);
    while (left.length > LONGEST && out.length < most - 1) {
        const head = left.slice(0, LONGEST), at = Math.max(head.lastIndexOf(". "), head.lastIndexOf("? "), head.lastIndexOf("! "));
        const cut = at > LONGEST / 3 ? at + 1 : Math.max(head.lastIndexOf(" "), 0) || LONGEST;
        out.push(left.slice(0, cut).trim());
        left = left.slice(cut).trim();
    }
    if (left) out.push(plain(left));
    return out;
}

export const NAG_MS = 300000;

/** @param {Record<string, number>} told @param {string} key @param {number} now @param {number} [gap] @returns {boolean} */
export function firstIn(told, key, now, gap = NAG_MS) {
    const fresh = !(key in told) || now - told[key] >= gap;
    if (fresh) told[key] = now;
    return fresh;
}
