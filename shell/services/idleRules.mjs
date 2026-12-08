import { afterText } from "./idleLadder.mjs";

export const ruleMax = 64;
export const ruleLength = 128;
export const hintMax = 8;

/**
 * @param {unknown} v
 * @returns {string}
 */
export function cleanApp(v) {
    return String(v ?? "").replace(/[\x00-\x1f\x7f]+/g, " ").replace(/\s+/g, " ").trim().slice(0, ruleLength);
}

/**
 * @param {unknown} v
 * @returns {string}
 */
export function normApp(v) {
    return cleanApp(v).toLowerCase().replace(/\.desktop$/, "");
}

/**
 * @param {unknown} v
 * @returns {string[]}
 */
function keysOf(v) {
    const n = normApp(v);
    if (!n) return [];
    const tail = n.split(".").pop() || "";
    return tail && tail !== n ? [n, tail] : [n];
}

/**
 * @param {unknown} rules
 * @returns {string[]}
 */
function ruleList(rules) {
    return Array.isArray(rules) ? rules.map(normApp).filter(x => x) : [];
}

/**
 * @param {unknown} rules
 * @param {unknown} name
 * @returns {boolean}
 */
export function matchesApp(rules, name) {
    const list = ruleList(rules);
    const n = normApp(name);
    if (!list.length || !n) return false;
    const keys = keysOf(n);
    return list.some(r => keys.includes(r) || (!n.includes(".") && keysOf(r).pop() === n));
}

/**
 * @param {unknown} list
 * @param {unknown} text
 * @returns {string[] | null}
 */
export function addRule(list, text) {
    const cur = Array.isArray(list) ? list.map(cleanApp).filter(x => x) : [];
    const name = cleanApp(text);
    if (!name || cur.length >= ruleMax) return null;
    if (cur.some(x => normApp(x) === normApp(name))) return null;
    return cur.concat([name]);
}

/**
 * @param {unknown} list
 * @param {unknown} name
 * @returns {string[]}
 */
export function removeRule(list, name) {
    const gone = normApp(name);
    return Array.isArray(list) ? list.map(cleanApp).filter(x => x && normApp(x) !== gone) : [];
}

/**
 * @typedef {{app?: string, reason?: string}} Hold
 * @typedef {{cls: string, workspace: number, fullscreen: boolean}} Win
 */

/**
 * @param {unknown} holds
 * @param {unknown} deny
 * @returns {Hold[]}
 */
export function filterHolds(holds, deny) {
    if (!Array.isArray(holds)) return [];
    return holds.filter(h => h && !matchesApp(deny, h.app));
}

/**
 * @param {Win[]} windows
 * @param {number[]} shown
 * @returns {Win[]}
 */
function onShown(windows, shown) {
    const ids = Array.isArray(shown) ? shown : [];
    return (Array.isArray(windows) ? windows : []).filter(w => w && w.cls && ids.includes(w.workspace));
}

/**
 * @param {string[]} names
 * @returns {string[]}
 */
function unique(names) {
    /** @type {string[]} */
    const out = [];
    for (const n of names) {
        const c = cleanApp(n);
        if (c && !out.some(x => normApp(x) === normApp(c))) out.push(c);
    }
    return out;
}

/**
 * @param {Win[]} windows
 * @param {number[]} shown
 * @param {unknown} allow
 * @returns {string[]}
 */
export function allowActive(windows, shown, allow) {
    if (!ruleList(allow).length) return [];
    return unique(onShown(windows, shown).filter(w => matchesApp(allow, w.cls)).map(w => w.cls));
}

/**
 * @param {object} o
 * @param {{id: number, hasFullscreen: boolean}[]} o.workspaces
 * @param {number[]} o.shown
 * @param {Win[]} o.windows
 * @param {unknown} o.deny
 * @returns {{held: boolean, apps: string[]}}
 */
export function fullscreenHold(o) {
    const shown = Array.isArray(o.shown) ? o.shown : [];
    const spaces = (Array.isArray(o.workspaces) ? o.workspaces : []).filter(w => w && w.hasFullscreen && shown.includes(w.id));
    if (!spaces.length) return { held: false, apps: [] };
    const windows = Array.isArray(o.windows) ? o.windows : [];
    let held = false;
    /** @type {string[]} */
    const apps = [];
    for (const ws of spaces) {
        const full = windows.filter(w => w && w.fullscreen && w.workspace === ws.id);
        const kept = full.filter(w => !matchesApp(o.deny, w.cls));
        if (!full.length || kept.length) held = true;
        for (const w of kept) apps.push(w.cls);
    }
    return { held, apps: unique(apps) };
}

/**
 * @param {object} o
 * @param {Win[]} o.windows
 * @param {number[]} o.shown
 * @param {Hold[]} o.holds
 * @param {unknown} o.allow
 * @param {unknown} o.deny
 * @returns {{allow: string[], deny: string[]}}
 */
export function suggestions(o) {
    const own = /^(quickshell|org\.quickshell|kuwai.*)$/i;
    const shownApps = onShown(o.windows, o.shown).map(w => w.cls).filter(c => !own.test(c));
    const allow = unique(shownApps).filter(c => !matchesApp(o.allow, c)).slice(0, hintMax);
    const loud = (Array.isArray(o.holds) ? o.holds : []).map(h => h && h.app ? String(h.app) : "")
        .concat((Array.isArray(o.windows) ? o.windows : []).filter(w => w && w.fullscreen).map(w => w.cls))
        .concat(shownApps)
        .filter(c => c && c !== "An app" && !own.test(c));
    const deny = unique(loud).filter(c => !matchesApp(o.deny, c)).slice(0, hintMax);
    return { allow, deny };
}

/**
 * @param {object} o
 * @param {boolean} [o.caffeine]
 * @param {string} [o.caffeineEnds]
 * @param {Hold[]} [o.holds]
 * @param {string[]} [o.allowApps]
 * @param {boolean} [o.fullscreen]
 * @param {string[]} [o.fullscreenApps]
 * @param {boolean} [o.mic]
 * @param {boolean} [o.cam]
 * @param {boolean} [o.sharing]
 * @param {boolean} [o.dictating]
 * @param {boolean} [o.stayAwake]
 * @returns {{kind: string, text: string}[]}
 */
export function holdLines(o) {
    /** @type {{kind: string, text: string}[]} */
    const out = [];
    if (o.caffeine) out.push({ kind: "caffeine", text: "Caffeine, " + (o.caffeineEnds || "until you turn it off") });
    for (const h of Array.isArray(o.holds) ? o.holds : []) {
        const app = cleanApp(h && h.app) || "An app";
        const why = cleanApp(h && h.reason);
        out.push({ kind: "app", text: why ? app + ": " + why : app + " asked to stay awake" });
    }
    for (const a of Array.isArray(o.allowApps) ? o.allowApps : []) out.push({ kind: "allow", text: a + " is open, on your keep-awake list" });
    if (o.fullscreen) {
        const apps = Array.isArray(o.fullscreenApps) ? o.fullscreenApps : [];
        out.push({ kind: "fullscreen", text: apps.length ? "Fullscreen: " + apps.join(", ") : "A fullscreen window" });
    }
    if (o.mic || o.cam) out.push({ kind: "call", text: "A call: " + (o.mic && o.cam ? "microphone and camera" : o.mic ? "microphone" : "camera") + " in use" });
    if (o.sharing) out.push({ kind: "share", text: "Sharing the screen" });
    if (o.dictating) out.push({ kind: "dictation", text: "Dictation" });
    if (o.stayAwake) out.push({ kind: "system", text: "The system's stay-awake switch" });
    return out;
}

/**
 * @param {object} o
 * @param {boolean} [o.enabled]
 * @param {boolean} [o.held]
 * @param {{saver: number, dim: number, lock: number, lockAnyway: number, off: number, sleep: number}} o.steps
 * @returns {string}
 */
export function nextStep(o) {
    if (o.enabled === false) return "Your own setup handles idle";
    const s = o.steps || { saver: 0, dim: 0, lock: 0, lockAnyway: 0, off: 0, sleep: 0 };
    const steps = [["Screensaver", s.saver], ["Dim", s.dim], ["Lock", s.lock], ["Screens off", s.off], ["Sleep", s.sleep]]
        .filter(x => Number(x[1]) > 0);
    if (s.lockAnyway > 0 && !(s.lock > 0)) steps.push(["Lock anyway", s.lockAnyway]);
    if (!steps.length) return o.held ? "All idle timers held" : "No idle steps set";
    steps.sort((a, b) => Number(a[1]) - Number(b[1]));
    return "Next: " + steps[0][0] + " in " + afterText(Number(steps[0][1]));
}
