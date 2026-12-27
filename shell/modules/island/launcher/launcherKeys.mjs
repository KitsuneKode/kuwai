// @ts-check
import { modeOf } from "../launcherModes.mjs";
export { digitRow as digitOf } from "../../../services/keychord.mjs";

/** @typedef {{ target: string, name: string }} Target */

export const NUMBERS = 9;
export const HISTORY = 20;
const ALIAS_MAX = 24;

/** @param {any} row @returns {string} */
export function shareableFile(row) {
    const path = row?.kind === "file" && row.dir === false ? row.path
        : row?.kind === "kura" && row.onDisk && row.hit?.onDisk && !["folder", "directory"].includes(row.hit.kind) ? row.hit.path : "";
    if (typeof path !== "string" || !path.startsWith("/") || /[\x00-\x1f\x7f]/.test(path)) return "";
    return path.slice(1).split("/").every(part => part && !part.startsWith(".")) ? path : "";
}

/** @param {any} r @returns {string} */
export function targetOf(r) {
    if (!r) return "";
    if (r.kind === "app") return r.entry && r.entry.id ? "app:" + r.entry.id : "";
    if (r.kind === "action") { const a = r.action || {}; return a.was || a.name ? "action:" + (a.was || a.name) : ""; }
    if (r.kind === "setting") return r.page ? "setting:" + r.page : "";
    if (r.kind === "bind") return r.aid && !r.fixed ? "bind:" + r.aid : "";
    return "";
}

/** @param {string} target @returns {{ kind: string, id: string }} */
export function splitTarget(target) {
    const m = /^(app|action|setting|bind):(.+)$/.exec(String(target || ""));
    return m ? { kind: m[1], id: m[2] } : { kind: "", id: "" };
}

/** @param {any} r @returns {{ text: string, what: string }} */
export function copyOf(r) {
    if (!r || r.kind === "header" || r.kind === "tips" || r.kind === "dock" || String(r.kind).startsWith("vault")) return { text: "", what: "" };
    if (r.kind === "file" || r.kind === "worktree") return { text: r.path || "", what: "path" };
    if (r.kind === "kura") return r.onDisk ? { text: r.hit && r.hit.path || "", what: "path" } : { text: "", what: "" };
    if (r.kind === "web") return { text: r.url || "", what: "link" };
    if (r.kind === "ext" && r.ext && r.ext.url) return { text: r.ext.url, what: "link" };
    if (r.kind === "calc") return r.name === "…" ? { text: "", what: "" } : { text: String(r.name).replace(/,(?=\d{3})/g, ""), what: "result" };
    if (r.kind === "emoji" || r.kind === "glyph" || r.kind === "symbol") return { text: r.ch || "", what: "character" };
    if (r.kind === "skill") return { text: r.name || "", what: "skill" };
    if (r.kind === "shell") return { text: r.cmd || "", what: "command" };
    return { text: r.name || "", what: "name" };
}

/** @param {string[] | null | undefined} list @returns {{ alias: string, target: string }[]} */
export function aliasesOf(list) {
    /** @type {{ alias: string, target: string }[]} */
    const out = [];
    for (const line of list || []) {
        const at = String(line).indexOf("\t");
        if (at > 0 && splitTarget(line.slice(at + 1)).kind) out.push({ alias: line.slice(0, at), target: line.slice(at + 1) });
    }
    return out;
}

/** @param {string} text @returns {string} */
export function cleanAlias(text) { return String(text || "").trim().toLowerCase().replace(/\s+/g, " "); }

/** @param {string} text @returns {string} */
export function aliasFault(text) {
    const alias = cleanAlias(text);
    if (!alias) return "";
    if (alias.length > ALIAS_MAX) return "Keep it to " + ALIAS_MAX + " letters";
    if (modeOf(alias) !== "search" || modeOf(alias + " ") !== "search" || /^(?:f |\/|todos?$|todos? |!)/.test(alias)) return "That already starts something else here";
    return /[\u0000-\u001f\u007f]/.test(alias) ? "Letters and numbers only" : "";
}

/**
 * The list with this target known by that alias, or by none when it's empty.
 * An alias opens one thing, so the one that had it lets it go.
 * @param {string[] | null | undefined} list @param {string} target @param {string} text @returns {string[]}
 */
export function withAlias(list, target, text) {
    const alias = cleanAlias(text);
    const kept = aliasesOf(list).filter(a => a.target !== target && a.alias !== alias).map(a => a.alias + "\t" + a.target);
    return alias && splitTarget(target).kind ? kept.concat([alias + "\t" + target]) : kept;
}

/** @param {any} r @returns {boolean} */
export function picks(r) { return !!r && r.kind !== "header" && r.kind !== "tips"; }

/**
 * The first row of the next or previous section, round the ends.
 * @param {any[]} rows @param {number} current @param {number} d @returns {number}
 */
export function sectionFrom(rows, current, d) {
    /** @type {number[]} */
    const starts = [];
    rows.forEach((r, i) => { if (picks(r) && (i === 0 || !picks(rows[i - 1]))) starts.push(i); });
    if (!starts.length) return current;
    if (d > 0) { const next = starts.find(i => i > current); return next === undefined ? starts[0] : next; }
    const own = starts.filter(i => i <= current).pop();
    const before = starts.filter(i => i < (own === undefined ? current : own)).pop();
    return own !== undefined && own < current ? own : before === undefined ? starts[starts.length - 1] : before;
}

/** @param {string[]} history @param {string} query @returns {string[]} */
export function remembered(history, query) {
    const q = String(query || "").trim();
    const mode = modeOf(q);
    if (q.length < 2 || (mode !== "search" && mode !== "modes" && mode !== "calc" && mode !== "pkg" && mode !== "shell")) return history;
    return [q].concat(history.filter(h => h !== q)).slice(0, HISTORY);
}

/** @param {any} e @returns {any} */
export function bindRow(e) {
    const parts = String(e.group || "").split("|");
    return { kind: "bind", name: e.text, text: e.text, group: e.group, sub: "Shortcut · " + parts.join(" · "), aid: e.aid, keys: e.keys, fixed: !!e.fixed };
}
