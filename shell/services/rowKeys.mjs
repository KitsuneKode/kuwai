// @ts-check
/**
 * Copies of the rows, each with a unique `rowKey` from `keyOf`; a repeated
 * key gets a count. A list keyed this way keeps its delegates across a search.
 * @template T
 * @param {T[]} rows
 * @param {(row: T) => string} keyOf
 * @returns {(T & { rowKey: string })[]}
 */
export function withKeys(rows, keyOf) {
    const seen = new Map();
    return (rows || []).map(r => {
        const base = String(keyOf(r));
        const n = seen.get(base) || 0;
        seen.set(base, n + 1);
        return Object.assign({}, r, { rowKey: n ? base + "#" + n : base });
    });
}

/**
 * @param {any} r  a row of the Keys palette
 * @returns {string}
 */
export function shortcutRowKey(r) {
    if (!r) return "none";
    if (r.header !== undefined) return "header:" + r.header;
    return "entry:" + String(r.id || r.aid || r.text || "");
}

/**
 * @param {any} r  a Settings search result
 * @returns {string}
 */
export function settingRowKey(r) {
    const page = r && r.section ? r.section.id || r.section.label || "" : "";
    const row = r && r.row ? (r.row.group || "") + "/" + (r.row.key || r.row.label || "") : "";
    return "setting:" + page + ":" + row;
}
