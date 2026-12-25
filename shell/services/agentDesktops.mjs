// @ts-check
import { agentName } from "../config/agentRegistry.mjs";

/** @typedef {{ id: string, agent: string, folder: string, net: boolean, tools?: boolean, since: number, w: number, h: number }} AgentDesktop */
/** @typedef {{ key: number, text: string, ctrl?: boolean, alt?: boolean, shift?: boolean, meta?: boolean }} KeyPress */

const NAMES = { mcp: "An agent", you: "You" };
/** @type {Record<number, string>} */
const KEYS = {
    16777217: "Tab", 16777218: "SHIFT+Tab", 16777219: "BackSpace", 16777220: "Return", 16777221: "Return", 16777222: "Insert", 16777223: "Delete",
    16777232: "Home", 16777233: "End", 16777234: "Left", 16777235: "Up", 16777236: "Right", 16777237: "Down", 16777238: "PageUp", 16777239: "PageDown",
    32: "space", 43: "plus", 44: "comma", 45: "minus", 46: "period", 47: "slash", 61: "equal"
};

/** @param {string} text @returns {AgentDesktop[]} */
export function read(text) {
    try {
        const d = JSON.parse(text);
        if (!d || d.v !== 1 || !Array.isArray(d.desktops)) return [];
        return d.desktops.filter((/** @type {any} */ x) => x && /^[a-z0-9][a-z0-9_-]{0,15}$/.test(String(x.id)) && x.w > 0 && x.h > 0)
            .map((/** @type {any} */ x) => ({ id: String(x.id), agent: String(x.agent || "").slice(0, 32), folder: String(x.folder || "").slice(0, 80),
                         net: x.net === true, tools: x.tools === true, since: Number(x.since) || 0, w: Number(x.w), h: Number(x.h) }));
    } catch (e) {
        return [];
    }
}

/** What else the list says: the agents a new desktop can open, and why the last start failed. @param {string} text @returns {{ startable: string[], failed: string, failedAt: number }} */
export function extra(text) {
    let d = null;
    try { d = JSON.parse(text); } catch (e) { d = null; }
    const failed = d && d.failed && typeof d.failed.message === "string" ? d.failed : null;
    return {
        startable: d && Array.isArray(d.startable) ? d.startable.filter((/** @type {any} */ x) => typeof x === "string" && /^[a-z0-9-]{1,32}$/.test(x)) : [],
        failed: failed ? failed.message.slice(0, 200) : "", failedAt: failed ? Number(failed.at) || 0 : 0
    };
}

/** While only watching: a key that means you want the desktop, not a move through the panel. @param {KeyPress} e @returns {boolean} */
export function takesOver(e) {
    if (e.ctrl || e.alt || e.meta) return false;
    if (e.key === 16777220 || e.key === 16777221) return true;
    return !!e.text && e.text.charCodeAt(0) >= 32 && e.text.charCodeAt(0) !== 127;
}

/** @param {string} agent @returns {string} */
export function nameOf(agent) {
    const a = String(agent || "mcp");
    return /** @type {Record<string, string>} */ (NAMES)[a] || agentName(a);
}

/** @param {AgentDesktop[]} list @param {number} i @returns {string} */
export function tabName(list, i) {
    const same = list.filter(d => d.agent === list[i].agent);
    return nameOf(list[i].agent) + (same.length > 1 ? " " + (same.indexOf(list[i]) + 1) : "");
}

/** @param {number} n @returns {string} */
export function countText(n) { return n <= 0 ? "" : n === 1 ? "1 agent desktop running" : n + " agent desktops running"; }

/** @param {AgentDesktop[]} list @returns {string} */
export function markText(list) {
    if (!list.length) return "";
    const who = list.length === 1 ? nameOf(list[0].agent) + " has" : list.length + " agents have";
    return who + " a desktop open, apart from yours · click to look";
}

/** @param {AgentDesktop} d @param {number} nowS @returns {string} */
export function detail(d, nowS) {
    const min = Math.max(0, Math.floor((nowS - d.since) / 60));
    const age = min < 1 ? "just started" : min < 60 ? min + " min" : Math.floor(min / 60) + " h " + (min % 60) + " min";
    const sees = d.folder ? "Sees " + d.folder + (d.tools ? " and your own tools" : "") : d.tools ? "Sees your own tools" : "Sees none of your files";
    return [sees, d.net ? "network on" : "no network", age].join(" · ");
}

/** @param {KeyPress} e @returns {{ type: string, text?: string, key?: string } | null} */
export function keyAction(e) {
    const mods = (e.ctrl ? "CTRL+" : "") + (e.alt ? "ALT+" : "") + (e.meta ? "SUPER+" : "");
    if (mods === "" && e.text && e.text.length > 0 && e.text.charCodeAt(0) >= 32 && e.text.charCodeAt(0) !== 127) return { type: "text", text: e.text };
    let name = KEYS[e.key] || "";
    if (!name && e.key >= 48 && e.key <= 57) name = String.fromCharCode(e.key);
    if (!name && e.key >= 65 && e.key <= 90) name = String.fromCharCode(e.key + 32);
    if (!name && e.key >= 16777264 && e.key <= 16777275) name = "F" + (e.key - 16777263);
    if (!name) return null;
    return { type: "key", key: mods + (e.shift && name.indexOf("SHIFT+") !== 0 ? "SHIFT+" : "") + name };
}

/** @param {number} v @param {number} shown @param {number} real @returns {number} */
export function toScreen(v, shown, real) { return shown > 0 ? Math.max(0, Math.min(real - 1, Math.round(v * real / shown))) : 0; }
