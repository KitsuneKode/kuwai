// @ts-check

/**
 * @typedef {{ say: string, does: string }} VoiceItem
 * @typedef {{ area: string, items: VoiceItem[] }} VoiceGroup
 * @typedef {{ header: string } | { say: string, does: string, area: string, header?: undefined }} VoiceRow
 */

const MAX_AREAS = 24;
const MAX_ITEMS = 40;
const MAX_CHARS = 160;

/** @param {unknown} v @returns {string} */
function text(v) {
    return String(v == null ? "" : v).replace(/\s+/g, " ").trim().slice(0, MAX_CHARS);
}

/** @param {unknown} raw @returns {VoiceGroup[]} */
export function parse(raw) {
    /** @type {unknown} */
    let doc = null;
    try { doc = JSON.parse(String(raw || "")); } catch (e) { return []; }
    if (!Array.isArray(doc)) return [];
    /** @type {VoiceGroup[]} */
    const out = [];
    for (const g of doc.slice(0, MAX_AREAS)) {
        if (!g || typeof g !== "object") continue;
        const area = text(g.area);
        const rawItems = /** @type {({ say?: unknown, does?: unknown } | null | undefined)[]} */ (Array.isArray(g.items) ? g.items : []);
        const items = rawItems.slice(0, MAX_ITEMS)
            .map(i => ({ say: text(i && i.say), does: text(i && i.does) }))
            .filter(i => i.say);
        if (area && items.length) out.push({ area: area, items: items });
    }
    return out;
}

/** @param {VoiceGroup[] | null | undefined} groups @returns {number} */
export function count(groups) {
    return (groups || []).reduce((n, g) => n + g.items.length, 0);
}

/** @param {VoiceGroup[] | null | undefined} groups @param {unknown} query @returns {VoiceRow[]} */
export function rows(groups, query) {
    const words = String(query || "").toLowerCase().split(/\s+/).filter(w => w);
    /** @type {VoiceRow[]} */
    const out = [];
    for (const g of groups || []) {
        const hits = g.items.filter(i => {
            const hay = (i.say + " " + i.does + " " + g.area).toLowerCase();
            return words.every(w => hay.includes(w));
        });
        if (!hits.length) continue;
        out.push({ header: g.area });
        for (const i of hits) out.push({ say: i.say, does: i.does, area: g.area });
    }
    return out;
}

/** @param {VoiceGroup | null | undefined} group @param {number} [n] @returns {string} */
export function examples(group, n) {
    /** @type {string[]} */
    const said = [];
    for (const i of (group && group.items) || []) {
        for (const p of i.say.split(" · ")) {
            if (said.length < (n || 3)) said.push(p.trim());
        }
    }
    return said.map(s => "“" + s + "”").join(", ");
}

/** @param {number} code @param {number} have @returns {"ready" | "missing" | "stalled"} */
export function stateAfter(code, have) {
    if (have > 0) return "ready";
    return code === 3 ? "missing" : "stalled";
}

/** @param {string} state @returns {string} */
export function problem(state) {
    if (state === "missing") return "Voice commands aren't installed on this computer";
    if (state === "stalled") return "Voice commands aren't responding";
    return "";
}

/** @param {string} state @param {VoiceGroup[] | null | undefined} groups @param {unknown} query @param {number} matches @returns {"unavailable" | "loading" | "nomatch" | "list"} */
export function view(state, groups, query, matches) {
    if (!(groups && groups.length)) {
        if (state === "missing" || state === "stalled") return "unavailable";
        return "loading";
    }
    return String(query || "").trim() && !matches ? "nomatch" : "list";
}

/** @param {VoiceRow[] | null | undefined} rows @param {number} current @param {number} delta @returns {number} */
export function step(rows, current, delta) {
    const list = rows || [];
    const n = list.length;
    if (!n) return -1;
    let i = current;
    for (let k = 0; k < n; k++) {
        i = i < 0 ? (delta > 0 ? 0 : n - 1) : i + delta;
        if (i < 0 || i >= n) return current;
        if (!list[i].header) return i;
    }
    return current;
}
