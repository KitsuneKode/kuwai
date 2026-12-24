// @ts-check
import { agentName } from "../config/agentRegistry.mjs";

/** @typedef {{ name: string, about: string, agents: string[], shared: boolean }} Skill */
/** Where you were when the launcher opened. @typedef {{ agent: string, place: string }} Origin */

const NAME = /^[A-Za-z0-9][A-Za-z0-9._:-]{0,95}$/;
const DOLLAR = ["codex"];

/** @param {string} raw @returns {Skill[] | null} */
export function parse(raw) {
    let doc;
    try { doc = JSON.parse(raw); } catch (e) { return null; }
    if (!doc || !Array.isArray(doc.skills)) return null;
    return doc.skills.filter((/** @type {any} */ s) => s && typeof s.name === "string" && NAME.test(s.name)).map((/** @type {any} */ s) => ({
        name: s.name, about: String(s.about || ""), shared: s.shared === true,
        agents: Array.isArray(s.agents) ? s.agents.filter((/** @type {unknown} */ a) => typeof a === "string") : []
    }));
}

/** @param {Skill[]} skills @param {(agent: string) => boolean} off @returns {Skill[]} */
export function shown(skills, off) {
    return skills.map(s => Object.assign({}, s, { agents: s.agents.filter(a => !off(a)) })).filter(s => s.shared || s.agents.length > 0);
}

/** @param {Skill} s @returns {string} */
export function owners(s) {
    const names = s.agents.map(a => agentName(a));
    if (!names.length) return "Shared";
    return names.length > 2 ? names.slice(0, 2).join(", ") + " +" + (names.length - 2) : names.join(", ");
}

/** @param {string} query @returns {string | null} */
export function askOf(query) {
    const m = /^\s*skills?\s+(.*)$/i.exec(String(query || ""));
    return m ? m[1].trim() : null;
}

/** @param {Skill} s @param {string[]} words @param {boolean} deep @returns {number} */
function rankOf(s, words, deep) {
    const name = s.name.toLowerCase(), parts = name.split(/[-_.:]+/), about = s.about.toLowerCase();
    if (name === words.join("-")) return 1000;
    let total = 0;
    for (const w of words) {
        if (name.startsWith(w)) total += 100;
        else if (parts.some(p => p.startsWith(w))) total += 80;
        else if (name.includes(w)) total += 50;
        else if (deep && new RegExp("(?:^|[^a-z0-9])" + w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")).test(about)) total += 20;
        else return 0;
    }
    return total / words.length;
}

/**
 * By name first, then by what it does. A single word in an ordinary search only looks at names.
 * @param {Skill[]} skills @param {string} text @param {{ asked: boolean, limit: number }} how @returns {Skill[]}
 */
export function find(skills, text, how) {
    const words = String(text || "").toLowerCase().replace(/^[/$]/, "").split(/\s+/).filter(Boolean);
    if (!words.length) return how.asked ? skills.slice(0, how.limit) : [];
    const deep = how.asked || words.length > 1;
    return skills.map(s => ({ s, r: rankOf(s, words, deep) })).filter(x => x.r > 0)
        .sort((a, b) => b.r - a.r || a.s.name.length - b.s.name.length || a.s.name.localeCompare(b.s.name)).slice(0, how.limit).map(x => x.s);
}

/** @param {Skill} s @param {Origin | null} from @returns {string} */
export function commandFor(s, from) {
    const agent = from && from.agent || (s.agents.length === 1 ? s.agents[0] : "");
    return (DOLLAR.includes(agent) ? "$" : "/") + s.name;
}

/** @param {Skill} s @param {Origin | null} from @returns {{ label: string, value: string }} */
export function copied(s, from) {
    const command = commandFor(s, from);
    if (!from) return { label: "Copied", value: command };
    const has = !from.agent || s.shared || s.agents.includes(from.agent);
    return { label: "Copied " + command, value: has ? "Paste it in " + from.place : from.place + " doesn’t have it" };
}

/** @param {Skill} s @param {Origin | null} from */
export function rowOf(s, from) {
    return { kind: "skill", name: commandFor(s, from), sub: [owners(s), s.about].filter(Boolean).join(" · "), skill: s, mark: "sparkle" };
}

/**
 * The agent in the window you came from.
 * @param {{ windowClass: string, sessions: any[], onScreen: (s: any) => boolean }} at @returns {Origin | null}
 */
export function originOf(at) {
    if (/^(?:com\.t3tools\.T3Code|t3code)$/i.test(at.windowClass)) return { agent: "", place: "T3 Code" };
    const s = at.sessions.find(x => x && x.src !== "t3" && at.onScreen(x));
    return s ? { agent: String(s.agent || ""), place: agentName(s.agent) } : null;
}
