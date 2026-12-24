// @ts-check
import * as data from "./agentRegistryData.mjs";

/**
 * @typedef {{ id: string, name: string, product: string, short: string, aliases: string[], drivers: string[], icon: string,
 *   marks?: Record<string, string>, color: string, tile: string[], commands: string[], processes: string[], homes: string[],
 *   hook?: { file: string, homes: string[], shape: string, says: string, gap?: string, events?: string[] }, hookGap?: string,
 *   release: { url?: string, npm?: string, native?: string, pattern?: string },
 *   install: { script?: string, shell?: string, npm?: string }, transcripts: string[], skills: string[] }} Agent
 * @typedef {{ stateKey?: string, agent?: string, t3?: { provider?: string } | null }} SessionLike
 * @typedef {{ id: string, name: string, on: boolean, accounts: { ref: string, name: string, on: boolean, direct: boolean }[] }} AgentRow
 */

/** @type {Agent[]} */
export const AGENTS = /** @type {any} */ (data.AGENTS);

/** @type {Record<string, Agent>} */
const INDEX = Object.create(null);
for (const a of AGENTS)
    for (const k of [a.id].concat(a.aliases, a.drivers)) INDEX[k.toLowerCase()] = a;

export const INSTANCE = "instance:";
const REF = /^[A-Za-z0-9][A-Za-z0-9:._-]{0,119}$/;
const WANTS_YOU = ["approval", "question", "request", "waiting"];

/** @param {unknown} name */
function bare(name) { return String(name || "").trim().replace(/^provider-instance:/i, "").replace(/^acpRegistry[_-]/i, ""); }

/** @param {unknown} name @returns {string} */
export function baseName(name) { return bare(name).replace(/[_-](\d+|\d+nd|personal|work|main|local|agent)$/i, ""); }

/** @param {unknown} name @returns {Agent | null} */
export function knownAgent(name) {
    const s = bare(name).toLowerCase().replace(/\s+/g, "-");
    return INDEX[s] || INDEX[baseName(s)] || null;
}

/** @param {unknown} name @returns {Agent | null} */
export function agentFor(name) {
    const known = knownAgent(name);
    if (known) return known;
    const part = baseName(name).toLowerCase().split(/[\s_-]+/).find(p => !!INDEX[p]);
    return part ? INDEX[part] : null;
}

/** @param {unknown} name @returns {string} */
export function agentId(name) { const a = agentFor(name); return a ? a.id : baseName(name).toLowerCase(); }

/** @param {string} s */
function capital(s) { return s ? s.charAt(0).toUpperCase() + s.slice(1) : ""; }

/** @param {unknown} name @param {string} [fallback] @returns {string} */
export function agentName(name, fallback) {
    const a = agentFor(name);
    return a ? a.name : capital(bare(name).replace(/-agent$/, "")) || fallback || "Agent";
}

/** @param {unknown} name @returns {string} */
export function productName(name) { const a = agentFor(name); return a ? a.product : capital(baseName(name)); }

/** @param {unknown} name @returns {string} */
export function iconOf(name) {
    const a = knownAgent(name);
    if (!a) return "";
    return (a.marks && a.marks[bare(name).toLowerCase().replace(/\s+/g, "-")]) || a.icon;
}

/** @returns {Record<string, string>} */
export function tints() {
    /** @type {Record<string, string>} */
    const out = {};
    for (const a of AGENTS) {
        if (!a.color) continue;
        out[a.id] = a.color;
        if (a.icon) out[a.icon] = a.color;
    }
    return out;
}

/** @returns {string} */
export function namePattern() {
    /** @type {string[]} */
    const words = [];
    for (const a of AGENTS)
        for (const w of [a.name, a.product, a.id].concat(a.aliases, a.commands)) {
            const k = w.toLowerCase();
            if (words.indexOf(k) < 0) words.push(k);
        }
    return words.sort((a, b) => b.length - a.length).map(w => w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&").replace(/[ -]/g, "[\\s-]+")).join("|");
}

/** @param {unknown} list @returns {string[]} */
export function cleanOff(list) {
    /** @type {string[]} */
    const out = [];
    for (const x of Array.isArray(list) ? list : []) {
        const s = String(x || "").trim();
        if (REF.test(s) && out.indexOf(s) < 0) out.push(s);
    }
    return out;
}

/** @param {string[]} off @param {unknown} name @returns {boolean} */
export function agentOff(off, name) { return off.length > 0 && off.indexOf(agentId(name)) >= 0; }

/** @param {string[]} off @param {unknown} instance @param {string} [driver] @returns {boolean} */
export function instanceOff(off, instance, driver) {
    if (!off.length) return false;
    const id = String(instance || "").replace(/^provider-instance:/, "");
    return off.indexOf(INSTANCE + id) >= 0 || agentOff(off, driver && driver !== "acpRegistry" ? driver : id);
}

/** @param {unknown} stateKey @returns {boolean} */
export function wantsYou(stateKey) { return WANTS_YOU.indexOf(String(stateKey || "")) >= 0; }

/** @param {string[]} off @param {SessionLike} s @returns {boolean} */
export function sessionOff(off, s) {
    if (!off.length || wantsYou(s.stateKey)) return false;
    return s.t3 && s.t3.provider ? instanceOff(off, s.t3.provider) : agentOff(off, s.agent);
}

/** @param {string[]} off @param {{ status?: string, provider?: string }} item @returns {boolean} */
export function threadOff(off, item) { return item.status !== "waiting" && instanceOff(off, item.provider); }

/** @param {string[]} off @param {{ agent?: string, state?: string, needs?: boolean }} pane @returns {boolean} */
export function paneOff(off, pane) { return !pane.needs && pane.state !== "waiting" && agentOff(off, pane.agent); }

/** @param {string[]} off @param {{ agent?: string, severity?: string }} event @returns {boolean} */
export function eventOff(off, event) { return event.severity !== "needs-you" && agentOff(off, event.agent); }

/** @param {string[]} off @param {string} kind @param {string[]} agents @returns {boolean} */
export function noteOff(off, kind, agents) {
    return off.length > 0 && (kind === "agent-done" || kind === "agent-error" || kind === "agent-limit")
        && agents.length > 0 && agents.every(a => instanceOff(off, a));
}

/**
 * @template {{ driver?: string, label?: string, accounts?: { refs?: string[] }[] }} P
 * @param {P[]} providers @param {string[]} off @returns {P[]}
 */
export function providersOn(providers, off) {
    if (!off.length) return providers;
    /** @type {P[]} */
    const out = [];
    for (const p of providers) {
        if (agentOff(off, p.driver || p.label)) continue;
        const all = p.accounts || [];
        const accounts = all.filter(a => !(a.refs && a.refs.length && a.refs.every(r => off.indexOf(r) >= 0)));
        if (accounts.length === all.length) out.push(p);
        else if (accounts.length) out.push(Object.assign({}, p, { accounts: accounts }));
    }
    return out;
}

/** @param {Record<string, { running?: number, finished?: number }> | null | undefined} by @param {string[]} off */
export function hiddenCounts(by, off) {
    const out = { running: 0, finished: 0 };
    for (const id of Object.keys(by || {})) {
        if (!instanceOff(off, id)) continue;
        const n = /** @type {any} */ (by)[id];
        out.running += n.running || 0;
        out.finished += n.finished || 0;
    }
    return out;
}

/** @param {string[]} off @param {string} ref @param {boolean} on @returns {string[]} */
export function withRef(off, ref, on) {
    const rest = off.filter(x => x !== ref);
    return on ? rest : cleanOff(rest.concat([ref]));
}

/**
 * @param {string[]} here @param {{ id: string, driver?: string, name?: string }[]} instances
 * @param {{ driver?: string, accounts?: { name?: string | null, refs?: string[], direct?: boolean }[] }[]} providers
 * @param {string[]} off @returns {AgentRow[]}
 */
export function settingsRows(here, instances, providers, off) {
    /** @type {Record<string, { ref: string, name: string, on: boolean, direct: boolean }[]>} */
    const by = Object.create(null);
    /** @param {string} name */
    const add = name => { const id = agentId(name); if (id && !by[id]) by[id] = []; return id; };
    for (const h of here) add(h);
    for (const o of off) if (o.indexOf(":") < 0) add(o);
    /** @param {string} id @param {string} ref @param {string} name */
    const account = (id, ref, name) => {
        if (by[id].some(x => x.ref === ref)) return;
        by[id].push({ ref: ref, name: name, on: off.indexOf(ref) < 0, direct: ref.indexOf(INSTANCE) !== 0 });
    };
    for (const i of instances)
        account(add(i.driver && i.driver !== "acpRegistry" ? i.driver : i.id), INSTANCE + i.id, String(i.name || ""));
    for (const p of providers) {
        const id = add(p.driver || "");
        if (!id) continue;
        for (const a of p.accounts || [])
            if (a.direct && a.refs && a.refs.length === 1) account(id, a.refs[0], String(a.name || ""));
    }
    for (const o of off) if (o.indexOf(":") > 0 && o.indexOf(INSTANCE) !== 0) account(add(o.slice(0, o.indexOf(":"))), o, "");
    const order = AGENTS.map(a => a.id);
    /** @param {string} id */
    const at = id => { const n = order.indexOf(id); return n < 0 ? order.length : n; };
    return Object.keys(by).sort((a, b) => at(a) - at(b) || a.localeCompare(b)).map(id => {
        /** @type {Record<string, number>} */
        const used = Object.create(null);
        const list = by[id].map(x => {
            const name = x.name || agentName(id);
            used[name] = (used[name] || 0) + 1;
            return Object.assign({}, x, { name: used[name] > 1 ? name + " " + used[name] : name });
        });
        return { id: id, name: agentName(id), on: off.indexOf(id) < 0, accounts: list.length > 1 ? list : [] };
    });
}
