// @ts-check

/**
 * @typedef {"screens" | "sleep" | "hibernate" | "reboot" | "poweroff"} Id
 * @typedef {{ id: Id, label: string, verb: string, glyph: string, bye: string, ends: boolean }} Action
 * @typedef {"ready" | "agents" | "updates" | "blocked" | "unknown"} Block
 * @typedef {{ can: Record<string, string>, sleep: Block, end: Block, ticket: string }} Answer
 * @typedef {{ step: "go" | "say" | "ask", id: Id, say: string, title: string, message: string, confirm: string, ends: boolean, ticket: string }} Verdict
 */

/** @type {Readonly<Record<Id, Action>>} */
export const ACTIONS = Object.freeze({
    screens: { id: "screens", label: "Turn off screens", verb: "turn off screens", glyph: "monitor", bye: "", ends: false },
    sleep: { id: "sleep", label: "Sleep", verb: "sleep", glyph: "moon-stars", bye: "suspend", ends: false },
    hibernate: { id: "hibernate", label: "Hibernate", verb: "hibernate", glyph: "snowflake", bye: "suspend", ends: false },
    reboot: { id: "reboot", label: "Restart", verb: "restart", glyph: "arrow-counter-clockwise", bye: "reboot", ends: true },
    poweroff: { id: "poweroff", label: "Shut Down", verb: "shut down", glyph: "power", bye: "poweroff", ends: true },
});

/** @type {Id[]} */
export const ORDER = ["screens", "sleep", "hibernate", "reboot", "poweroff"];

/** @type {Block[]} */
const BLOCKS = ["ready", "agents", "updates", "blocked", "unknown"];

/** @param {unknown} id @returns {Action | null} */
export function action(id) {
    return ORDER.includes(/** @type {Id} */ (id)) ? ACTIONS[/** @type {Id} */ (id)] : null;
}

/** @param {string} label @returns {string} */
export function sentence(label) {
    const s = String(label || "");
    return s.charAt(0) + s.slice(1).toLowerCase();
}

/** @param {string} id @param {string} bin @param {string} [ticket] @returns {string[]} */
export function command(id, bin, ticket) {
    const pause = ticket ? ["--pause-agents", ticket] : [];
    if (id === "sleep") return [bin + "/kuwai", "sleep", ...pause];
    if (id === "hibernate") return [bin + "/kuwai-sleep", "hibernate", ...pause];
    if (id === "reboot") return ["systemctl", "reboot"];
    if (id === "poweroff") return ["systemctl", "poweroff"];
    return [];
}

/** @param {unknown} v @returns {Block} */
function block(v) {
    return BLOCKS.includes(/** @type {Block} */ (v)) ? /** @type {Block} */ (v) : "unknown";
}

/** @param {unknown} text @returns {Answer} */
export function reading(text) {
    /** @type {any} */
    let o = null;
    try { o = JSON.parse(String(text || "")); } catch (e) { o = null; }
    if (!o || typeof o !== "object") o = {};
    const said = o.can && typeof o.can === "object" ? o.can : {};
    /** @type {Record<string, string>} */
    const can = {};
    for (const id of ORDER) can[id] = typeof said[id] === "string" ? said[id] : "";
    return { can, sleep: block(o.sleep), end: block(o.end), ticket: typeof o.ticket === "string" ? o.ticket : "" };
}

/** @param {string} said @returns {"yes" | "asks" | "no" | "unknown"} */
export function able(said) {
    const s = String(said || "");
    if (!s) return "unknown";
    if (s.startsWith("challenge")) return "asks";
    return s.startsWith("yes") || s.startsWith("inhib") ? "yes" : "no";
}

/** @param {Answer} answer @returns {Id[]} */
export function onLock(answer) {
    return ORDER.filter(id => {
        if (id === "screens") return true;
        const a = able(answer.can[id]);
        return id === "hibernate" ? a === "yes" : a !== "no";
    });
}

const UPDATING = "An update is installing. Try again when it’s done.";

/** @type {Record<string, string>} */
const BLOCKED = {
    sleep: "An app is keeping this computer awake. Unlock to see which one.",
    hibernate: "An app is keeping this computer awake. Unlock to see which one.",
    reboot: "An app is blocking the restart. Unlock to see which one.",
    poweroff: "An app is blocking the shutdown. Unlock to see which one.",
};

/** @param {string} id @returns {string} */
export function refused(id) {
    const a = action(id);
    return a ? "Couldn’t " + a.verb + ". Unlock and try again." : "";
}

/** @param {Id} id @param {Partial<Verdict>} rest @returns {Verdict} */
function verdictOf(id, rest) {
    return Object.assign({ step: "go", id, say: "", title: "", message: "", confirm: "", ends: ACTIONS[id].ends, ticket: "" }, rest);
}

/**
 * @param {Id} id
 * @param {Answer} answer
 * @param {{ updating?: boolean, review?: boolean }} [updates]
 * @returns {Verdict}
 */
export function verdict(id, answer, updates) {
    const a = ACTIONS[id];
    if (id === "screens") return verdictOf(id, {});
    const held = a.ends ? answer.end : answer.sleep;
    if ((updates && updates.updating) || held === "updates") return verdictOf(id, { step: "say", say: UPDATING });
    if (able(answer.can[id]) === "asks") return verdictOf(id, { step: "say", say: "Unlock to " + a.verb + "." });
    if (held === "blocked") return verdictOf(id, { step: "say", say: BLOCKED[id] });
    const name = sentence(a.label);
    if (a.ends) return verdictOf(id, {
        step: "ask", title: name + " now?", confirm: name,
        message: updates && updates.review ? "The last update didn’t finish. Unlock and check it first."
            : "Open apps will close. Unsaved work will be lost.",
    });
    if (held === "agents") return verdictOf(id, {
        step: "ask", title: name + " while work is running?", confirm: name + " anyway",
        message: "It may be interrupted.", ticket: answer.ticket,
    });
    return verdictOf(id, {});
}
