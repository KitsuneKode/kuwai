// @ts-check

export const MAX_HITS = 999;

/**
 * @param {string} text
 * @returns {string}
 */
export function joinLines(text) {
    return String(text || "")
        .replace(/\r\n?/g, "\n")
        .split(/\n[ \t]*\n+/)
        .map(block => block.split("\n").map(line => line.trim()).filter(line => line !== "").join(" ").replace(/[ \t]{2,}/g, " "))
        .filter(block => block !== "")
        .join("\n\n");
}

/**
 * @param {string} text
 * @param {string} query
 * @returns {{ start: number, end: number }[]}
 */
export function findMatches(text, query) {
    const needle = String(query || "");
    const hay = String(text || "");
    if (!needle.trim() || !hay) return [];
    const pattern = new RegExp(needle.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "gi");
    const hits = [];
    let m;
    while ((m = pattern.exec(hay)) !== null && hits.length < MAX_HITS) {
        hits.push({ start: m.index, end: m.index + m[0].length });
        if (m[0].length === 0) pattern.lastIndex++;
    }
    return hits;
}

/**
 * @param {number} at
 * @param {number} count
 * @param {number} dir
 * @returns {number}
 */
export function stepMatch(at, count, dir) {
    if (count <= 0) return -1;
    if (at < 0 || at >= count) return dir < 0 ? count - 1 : 0;
    return ((at + (dir < 0 ? -1 : 1)) % count + count) % count;
}

/**
 * @param {number} at
 * @param {number} count
 * @param {string} query
 * @returns {string}
 */
export function matchLabel(at, count, query) {
    if (!String(query || "").trim()) return "";
    if (count <= 0) return "No matches";
    const total = count >= MAX_HITS ? MAX_HITS + "+" : String(count);
    return (at >= 0 ? at + 1 : 0) + "/" + total;
}

/**
 * @param {{ shot?: boolean, path?: unknown } | null | undefined} entry
 * @returns {string}
 */
export function liveTextPath(entry) {
    if (!entry || !entry.shot || typeof entry.path !== "string") return "";
    const path = entry.path;
    if (!path.startsWith("/") || /[\0\n\r]/.test(path) || /(^|\/)\.\.(\/|$)/.test(path)) return "";
    return path;
}
