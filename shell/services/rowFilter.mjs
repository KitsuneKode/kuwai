// @ts-check

/** @param {string} q @returns {string[]} */
export function words(q) {
    return String(q || "").toLowerCase().split(/\s+/).filter(w => w !== "");
}

/**
 * Every word of the query is somewhere in the row's fields (case ignored, any order).
 * @param {string[]} fields @param {string} query
 */
export function matches(fields, query) {
    const want = words(query);
    if (!want.length) return true;
    const hay = fields.map(f => String(f === null || f === undefined ? "" : f).toLowerCase()).join("\u0000");
    return want.every(w => hay.indexOf(w) >= 0);
}

/**
 * An app is found by its name, its command and the last part of its id (never "com." or ".scope").
 * @param {{ label?: string, main?: string, id?: string }} r
 * @returns {string[]}
 */
export function activityFields(r) {
    const id = String(r.id || "").split(".").pop() || "";
    return [r.label || "", r.main || "", id];
}

/**
 * @param {{ title?: string, proc?: string, what?: string, project?: string, sub?: string, port?: number, host?: string, agent?: string, parentApp?: string }} r
 * @returns {string[]}
 */
export function portFields(r) {
    const port = r.port ? String(r.port) : "";
    return [r.title || "", r.proc || "", r.what || "", r.project || "", r.sub || "", port, port ? ":" + port : "", r.host || "", r.agent || "", r.parentApp || ""];
}

/**
 * The keys whose rows match, in their order.
 * @template T
 * @param {string[]} keys @param {Record<string, T>} rows @param {string} query
 * @param {(row: T) => string[]} fields
 * @returns {string[]}
 */
export function pick(keys, rows, query, fields) {
    if (!words(query).length) return keys.slice();
    return keys.filter(k => rows[k] !== undefined && matches(fields(rows[k]), query));
}

/**
 * The header's count: "41 apps", or "3 of 41" while a filter is on.
 * @param {number} shown @param {number} total @param {string} query @param {string} one @param {string} many
 */
export function countText(shown, total, query, one, many) {
    if (words(query).length) return shown + " of " + total;
    return total + " " + (total === 1 ? one : many);
}

/**
 * Whether a key typed on a list starts its filter: a printable character with no Ctrl, Alt or Super.
 * "/" opens the field without typing itself; so does Ctrl+F.
 * @param {{ text: string, ctrl: boolean, alt: boolean, meta: boolean, f: boolean }} k
 * @returns {"" | "open" | "type"}
 */
export function starts(k) {
    if (k.ctrl && k.f && !k.alt && !k.meta) return "open";
    if (k.ctrl || k.alt || k.meta) return "";
    const t = String(k.text || "");
    if (t === "/") return "open";
    if (t.length !== 1 || /\s/.test(t) || t.charCodeAt(0) < 32 || t.charCodeAt(0) === 127) return "";
    return "type";
}
