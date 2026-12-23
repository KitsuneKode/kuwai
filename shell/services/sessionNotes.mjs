// @ts-check

const SAID = /^kuwai:say:(ok|info|error),([a-z0-9-]*),(\d{1,5}),([^]+)$/;
const HINT = /^kuwai:hint:([^]*)$/;
const SHORT = 64;
const GLYPH = { ok: "check-circle", info: "info", error: "warning" };

/** @typedef {{ kind: "note" | "card" | "hint", tone: "ok" | "info" | "error", glyph: string, ms: number, label: string, value: string }} Said */

/** @param {string} text @returns {[string, string]} */
function halves(text) {
    const dash = text.indexOf(" — ");
    if (dash > 0) return [text.slice(0, dash).trim(), upper(text.slice(dash + 3).trim())];
    const stop = text.indexOf(". ");
    return stop > 0 ? [text.slice(0, stop).trim(), text.slice(stop + 2).trim()] : [text.trim(), ""];
}

/** @param {string} s @returns {string} */
function upper(s) { return s.charAt(0).toUpperCase() + s.slice(1); }

/** @param {string} text @returns {Said | null} */
export function said(text) {
    const t = String(text || ""), hint = HINT.exec(t);
    if (hint) {
        const [label, value] = halves(hint[1]);
        return { kind: "hint", tone: "info", glyph: "arrows-out-cardinal", ms: 600000, label, value };
    }
    const m = SAID.exec(t);
    if (!m) return null;
    const tone = /** @type {"ok" | "info" | "error"} */ (m[1]);
    const [label, value] = halves(m[4]);
    const long = tone === "error" || label.length + value.length > SHORT;
    return { kind: long ? "card" : "note", tone, glyph: m[2] || GLYPH[tone], ms: Math.max(1800, Number(m[3])), label, value };
}
