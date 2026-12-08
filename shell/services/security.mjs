// @ts-check

/**
 * @typedef {{ name: string, file: string, line: number, kind: string, movable: boolean }} ShellSecret
 * @typedef {{ name: string, where: string, hint: string, movable: boolean }} ShellRow
 * @typedef {{ level: string, message: string }} StackRow
 * @typedef {{ total: number, level: string, title: string, issues: StackRow[] }} StackSummary
 */

/** @type {Record<string, string>} */
const HINTS = { commented: "commented out: delete the line", inline: "inside a command", fish: "set in fish" };

/** @param {string} file @returns {string} */
export function fileName(file) {
    const parts = String(file || "").split("/").filter(x => x);
    return parts.length ? parts[parts.length - 1] : "";
}

/** @param {unknown} list @returns {ShellRow[]} */
export function shellRows(list) {
    if (!Array.isArray(list)) return [];
    /** @type {ShellRow[]} */
    const out = [];
    const seen = new Set();
    for (const raw of list) {
        if (!raw || typeof raw !== "object") continue;
        const h = /** @type {Partial<ShellSecret>} */ (raw);
        if (typeof h.name !== "string" || !/^[A-Z][A-Z0-9_]*$/.test(h.name)) continue;
        const file = fileName(String(h.file || ""));
        const line = Math.max(0, Math.floor(Number(h.line) || 0));
        const key = h.name + "\u0000" + file + "\u0000" + line;
        if (seen.has(key)) continue;
        seen.add(key);
        const where = file ? "In " + file + (line ? ", line " + line : "") : "In a shell file";
        out.push({ name: h.name, where, hint: HINTS[String(h.kind || "")] || "", movable: h.movable === true });
    }
    return out;
}

/** @param {unknown} rows @returns {StackSummary} */
export function stackSummary(rows) {
    /** @type {StackRow[]} */
    const all = Array.isArray(rows)
        ? rows.filter(r => r && typeof r === "object" && ["ok", "warn", "bad"].includes(r.level) && typeof r.message === "string")
            .map(r => ({ level: String(r.level), message: String(r.message) }))
        : [];
    const issues = all.filter(r => r.level !== "ok").sort((a, b) => (a.level === "bad" ? 0 : 1) - (b.level === "bad" ? 0 : 1));
    const bad = issues.filter(r => r.level === "bad").length;
    const level = bad ? "bad" : issues.length ? "warn" : "ok";
    const title = !all.length ? ""
        : level === "ok" ? "Stack healthy · " + all.length + (all.length === 1 ? " check passes" : " checks pass")
        : bad ? "The session stack needs attention"
        : issues.length === 1 ? "1 stack warning" : issues.length + " stack warnings";
    return { total: all.length, level, title, issues };
}

/** @param {string} fingerprint @returns {string} */
export function shortPrint(fingerprint) {
    const fp = String(fingerprint || "").replace(/^SHA256:/, "");
    return fp.length > 10 ? fp.slice(0, 10) + "…" : fp;
}
