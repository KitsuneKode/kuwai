// @ts-check
import * as Links from "./links.mjs";

export const MAX_TEXT = 8192;
export const MAX_ARG = 2048;
export const MAX_ARGS = 32;
export const MAX_ACTIONS = 3;
export const MAX_LABEL = 40;
export const ACTION_PREFIX = "omarchy-action-";

const LAUNCHERS = new Set(["omarchy-launch-about", "omarchy-launch-manual"]);

/** @param {unknown} value @returns {unknown} */
function decode(value) {
    if (Array.isArray(value)) return value;
    const text = String(value ?? "");
    if (!text || text.length > MAX_TEXT) return null;
    try { return JSON.parse(text); } catch (e) { return null; }
}

/** @param {unknown} value @returns {string[] | null} */
export function parseArgv(value) {
    const argv = decode(value);
    if (!Array.isArray(argv) || argv.length === 0 || argv.length > MAX_ARGS) return null;
    for (const a of argv) {
        if (typeof a !== "string" || a.length > MAX_ARG || a.indexOf("\u0000") >= 0) return null;
    }
    if (argv[0] === "xdg-open") {
        if (argv.length !== 2 || !Links.safeLink(argv[1]) || /[\s\u0000-\u001f\u007f-\u009f]/.test(argv[1])) return null;
        return argv.slice();
    }
    return argv.length === 1 && LAUNCHERS.has(argv[0]) ? argv.slice() : null;
}

/** @param {unknown} value @returns {{ text: string, argv: string[] }[]} */
export function parseActions(value) {
    const list = decode(value);
    if (!Array.isArray(list) || list.length === 0 || list.length > MAX_ACTIONS) return [];
    /** @type {{ text: string, argv: string[] }[]} */
    const out = [];
    for (const entry of list) {
        if (!entry || typeof entry !== "object" || typeof entry.label !== "string") return [];
        const text = entry.label.replace(/[\u0000-\u001f\u007f-\u009f]/g, " ").trim().slice(0, MAX_LABEL);
        const argv = parseArgv(entry.argv);
        if (!text || !argv) return [];
        out.push({ text, argv });
    }
    return out;
}

/** @param {unknown} value @returns {string} */
export function safeGlyph(value) {
    const text = typeof value === "string" ? value : "";
    if (!text || text.length > 16 || /[\u0000-\u001f\u007f-\u009f]/.test(text)) return "";
    return text;
}

/** @param {Record<string, unknown> | null | undefined} hints @returns {{ click: string[] | null, actions: { id: string, text: string, argv: string[] }[], glyph: string }} */
export function notifExtras(hints) {
    const h = hints || {};
    const actions = parseActions(h["omarchy-actions"]).map((a, i) => ({ id: ACTION_PREFIX + i, text: a.text, argv: a.argv }));
    const click = parseArgv(h["omarchy-exec-argv"]) || (actions.length ? actions[0].argv : null);
    return { click, actions, glyph: safeGlyph(h["omarchy-glyph"]) };
}

/** @param {Record<string, unknown> | null | undefined} hints @param {unknown} id @returns {string[] | null} */
export function actionArgv(hints, id) {
    const s = String(id || "");
    if (!s.startsWith(ACTION_PREFIX)) return null;
    const hit = notifExtras(hints).actions.find(a => a.id === s);
    return hit ? hit.argv : null;
}

/** @param {unknown} passwordFile @param {unknown} fingerFile @param {unknown} [ownFile] @returns {{ password: string, finger: string }} */
export function lockPam(passwordFile, fingerFile, ownFile) {
    if (!passwordFile) return ownFile ? { password: "kuwai-lock", finger: "kuwai-lock" } : { password: "login", finger: "login" };
    return { password: "omarchy-lock-password", finger: fingerFile ? "omarchy-lock-fingerprint" : "omarchy-lock-password" };
}

/** @param {unknown} home @returns {string} */
export function indicators(home) {
    return String(home || "") + "/.local/state/omarchy/indicators";
}
