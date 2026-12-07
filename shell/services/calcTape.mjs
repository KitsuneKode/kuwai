// @ts-check

/**
 * The calculator's tape for this session: what you worked out, newest first.
 * Kept in memory only (Island holds it while panels come and go).
 * @typedef {{ expr: string, value: string, at?: number }} Entry
 */

export const MAX = 12;

/** @param {Entry[] | null | undefined} tape @param {Entry | null | undefined} entry @returns {Entry[]} */
export function push(tape, entry) {
    const list = Array.isArray(tape) ? tape : [];
    if (!entry || !String(entry.value || "").trim() || String(entry.value) === "…") return list.slice(0, MAX);
    /** @type {Entry} */
    const e = { expr: String(entry.expr || "").trim(), value: String(entry.value).trim(), at: Number(entry.at) || 0 };
    const head = list[0];
    if (head && head.expr === e.expr && head.value === e.value) return list.slice(0, MAX);
    return [e].concat(list).slice(0, MAX);
}

/** @param {string} value @returns {string} */
export function numberOf(value) {
    const m = /^\s*([-−]?)\s*((?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?(?:e[-+]?\d+)?|\.\d+)/i.exec(String(value || ""));
    if (!m) return "";
    return (m[1] ? "-" : "") + m[2].replace(/,/g, "");
}

/** @param {Entry[] | null | undefined} tape @returns {string} */
export function last(tape) {
    return Array.isArray(tape) && tape.length ? numberOf(tape[0].value) : "";
}

/** @param {string} query @param {Entry[] | null | undefined} tape @returns {string} */
export function resolve(query, tape) {
    const q = String(query || "");
    const n = last(tape);
    if (!n) return q;
    const v = n.startsWith("-") ? "(" + n + ")" : n;
    return q.replace(/(^|[^\w.])(ans|_)(?=$|[^\w.])/gi, (_m, lead) => lead + v);
}

/** @param {string} query @returns {boolean} */
export function mentionsLast(query) {
    return /(^|[^\w.])(ans|_)(?=$|[^\w.])/i.test(String(query || ""));
}
