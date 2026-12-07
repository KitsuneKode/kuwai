// @ts-check

/**
 * The launcher's modes, by the query's first character, and what each one
 * offers: its title, its footer hints, its verbs, and how a row commits.
 *
 *   =  calculator    +  packages    !  processes and ports
 *   :  emoji         ;  glyphs      >  every mode and action
 *
 * @typedef {"search" | "calc" | "pkg" | "proc" | "emoji" | "glyph" | "modes"} ModeId
 * @typedef {{ id: ModeId, prefix: string, title: string, sub: string, glyph: string }} Mode
 * @typedef {"tap" | "hold" | "none"} CommitKind
 * @typedef {{ kind?: string, end?: string, pkg?: { installed?: boolean, aur?: boolean, flatpak?: boolean } }} Row
 * @typedef {{ query: string, row?: Row | null, onDock?: boolean, tips?: boolean, textScale?: number, tape?: boolean }} HintContext
 */

/** @type {Readonly<Record<ModeId, Mode>>} */
export const MODES = Object.freeze({
    search: { id: "search", prefix: "", title: "Search", sub: "Apps, windows, actions and files", glyph: "" },
    calc: { id: "calc", prefix: "= ", title: "Calculator", sub: "Math, units, currencies", glyph: "=" },
    emoji: { id: "emoji", prefix: ":", title: "Emoji", sub: "Search by name, type it", glyph: "\u{f0785}" },
    glyph: { id: "glyph", prefix: ";", title: "Glyphs", sub: "Nerd Font symbols", glyph: "\u{f0f3c}" },
    proc: { id: "proc", prefix: "!", title: "Processes", sub: "End a process or free a port (! 3000)", glyph: "\u{f0675}" },
    pkg: { id: "pkg", prefix: "+ ", title: "Packages", sub: "Search Arch, AUR and Flatpak (+ firefox)", glyph: "\u{f03d7}" },
    modes: { id: "modes", prefix: ">", title: "Modes", sub: "Every mode and action", glyph: ">" }
});

/** @type {ReadonlyArray<ModeId>} */
export const PICKER = Object.freeze(["calc", "emoji", "glyph", "proc", "pkg"]);

/** @type {Readonly<Record<string, string>>} */
export const VERBS = Object.freeze({
    findpkg: "Search", app: "Open", window: "Switch to", action: "Run", calc: "Copy", mode: "Use",
    emoji: "Type", glyph: "Type", file: "Open", web: "Search", timer: "Start", pkg: "Install", proc: "End"
});

const PROC_WORDS = /^\s*(?:kill(?:all)?|pkill|force[ -]?quit)\s+(?:port\s+)?(\S.*)$/i;
const PORT_WORDS = /^\s*(?:free\s+)?port\s+(:?\d{1,5})\s*$/i;

/** @param {string} query @returns {string | null} */
export function procWords(query) {
    const m = PROC_WORDS.exec(query) || PORT_WORDS.exec(query);
    return m ? m[1] : null;
}

/** @param {string} query @returns {ModeId} */
export function modeOf(query) {
    const q = String(query || "");
    if (/^\s*=/.test(q)) return "calc";
    if (/^\s*\+/.test(q)) return "pkg";
    if (/^\s*!/.test(q) || procWords(q) !== null) return "proc";
    if (q.startsWith(">")) return "modes";
    if (q.startsWith(":")) return "emoji";
    if (q.startsWith(";")) return "glyph";
    return "search";
}

/** @param {string} query @returns {string} */
export function bodyOf(query) {
    const q = String(query || "");
    switch (modeOf(q)) {
    case "calc": return q.replace(/^\s*=\s*/, "");
    case "pkg": return q.replace(/^\s*\+\s*/, "");
    case "proc": return /^\s*!/.test(q) ? q.replace(/^\s*!\s*/, "") : procWords(q) || "";
    case "modes": case "emoji": case "glyph": return q.slice(1);
    default: return q;
    }
}

/** @param {string} query @returns {boolean} */
export function searchesFiles(query) {
    return modeOf(query) === "search" && String(query || "").trim().length >= 3;
}

/** @param {Row | null | undefined} row @returns {CommitKind} */
export function commitOf(row) {
    if (!row || !row.kind) return "none";
    if (row.kind === "pkg") return row.pkg && row.pkg.installed ? "hold" : "tap";
    if (row.kind === "proc") return row.end === "hold" ? "hold" : row.end === "none" ? "none" : "tap";
    if (row.kind === "header" || row.kind === "tips") return "none";
    return "tap";
}

/** @param {Row | null | undefined} row @returns {string} */
export function verbOf(row) {
    if (!row || !row.kind) return "";
    if (row.kind === "pkg") return row.pkg && row.pkg.installed ? "Remove" : row.pkg && row.pkg.aur ? "Review" : "Install";
    return VERBS[row.kind] || "";
}

/** @param {HintContext} ctx @returns {string[][]} */
export function hints(ctx) {
    const esc = ["esc", ctx.query !== "" ? "Clear" : "Close"];
    const row = ctx.row || null;
    const kind = row && row.kind;
    const big = (ctx.textScale || 1) >= 1.5;
    if (kind === "file") return [["↵", "Open"], ["Ctrl+↵", "Folder"], ["Alt+↵", "Copy path"], esc];
    if (ctx.onDock) return [["←→", "App"], ["↵", "Open"], ["Alt+1–8", "Open one"], esc];
    const mode = modeOf(ctx.query);
    if (mode === "proc") return [commitOf(row) === "hold" ? ["Hold ↵", "End"] : ["↵", "End"], ["Hold Ctrl+↵", "Force quit"]].concat(big ? [] : [esc]);
    if (mode === "pkg" && kind === "pkg") return [commitOf(row) === "hold" ? ["Hold ↵", verbOf(row)] : ["↵", verbOf(row)], esc];
    if (mode === "calc" && kind === "calc") return [["↵", "Copy"], ["Ctrl+↵", "Pin"]].concat(ctx.tape ? [["↑", "Recall"]] : []).concat(big ? [] : [esc]);
    if (ctx.tips) return [["Tab", "Try one"], ["↵", "Fill in"], esc];
    return [["↑↓", "Choose"], ["↵", "Open"], esc];
}
