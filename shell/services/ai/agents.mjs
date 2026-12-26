// @ts-check

/** @typedef {{ id: string, name: string, via: string, free: boolean, images: boolean }} Model */
/** @typedef {{ models: Model[], model: string }} Offer */
/** @typedef {{ id: string, state: string }} Found */
/** @typedef {{ kind: string, agent: string, id: string, name: string, about: string, free: boolean, section: string }} Row */

/** @type {Record<string, { name: string, from: string, place: string, goes: string, login: string[], update: string }>} */
export const AGENTS = {
    codex: { name: "ChatGPT", from: "ChatGPT, with your account", place: "OpenAI", goes: "Your messages go to OpenAI.",
        login: ["codex", "login"], update: "Codex" },
    opencode: { name: "OpenCode", from: "OpenCode", place: "OpenCode", goes: "Your messages go to the service that runs the model.",
        login: ["opencode", "auth", "login"], update: "OpenCode" },
};
const STATES = ["ready", "signed-out", "missing", "old"];

/** @param {any} id @returns {boolean} */
export function known(id) { return typeof id === "string" && Object.prototype.hasOwnProperty.call(AGENTS, id); }

/** @param {string} agent @returns {string} */
export function nameOf(agent) { return known(agent) ? AGENTS[agent].name : "This computer"; }

/** `kuwai-chat list`, checked. @param {string} text @returns {Found[]} */
export function readSurvey(text) {
    let d;
    try { d = JSON.parse(text); } catch (e) { return []; }
    const list = d && Array.isArray(d.agents) ? d.agents : [];
    return list.filter(/** @param {any} a */ a => a && known(a.id) && STATES.indexOf(a.state) >= 0)
        .map(/** @param {any} a */ a => ({ id: a.id, state: a.state }));
}

/** An `agent.ready` line, checked. @param {any} ev @returns {Offer} */
export function readOffer(ev) {
    const list = ev && Array.isArray(ev.models) ? ev.models : [];
    const models = list.filter(/** @param {any} m */ m => m && typeof m.id === "string" && m.id)
        .map(/** @param {any} m */ m => ({ id: m.id, name: String(m.name || m.id).slice(0, 80), via: String(m.via || "").slice(0, 60),
            free: m.free === true, images: m.images !== false }));
    return { models: models, model: String(ev && ev.model || "") };
}

/** @param {Offer | undefined} offer @param {string} id @returns {Model | null} */
export function modelOf(offer, id) { return (offer ? offer.models : []).filter(m => m.id === id)[0] || null; }

/** What answers, on one line. @param {string} agent @param {Model | null} model @returns {string} */
export function whoLine(agent, model) {
    if (!known(agent)) return "On this computer";
    if (agent === "codex") return AGENTS.codex.from;
    return model && model.via && !/^opencode/i.test(model.via) ? model.via + ", through OpenCode" : "OpenCode";
}

/** Where the words go, as a sentence. @param {string} agent @param {Model | null} model @returns {string} */
export function goesLine(agent, model) {
    if (!known(agent)) return "Nothing you write leaves this computer.";
    if (model && model.free) return "Your messages go to OpenCode. Whoever runs a free model may learn from them.";
    if (agent === "opencode" && model && model.via) return "Your messages go to " + model.via + ".";
    return AGENTS[agent].goes;
}

/** The name for the pill and under an answer. @param {string} agent @param {string} id @param {Offer | undefined} offer @returns {string} */
export function modelName(agent, id, offer) {
    const m = modelOf(offer, id);
    if (m) return m.name;
    return id ? id.split("/").pop() || id : nameOf(agent);
}

/** The fullest window of a plan, or null. @param {any} limits @returns {{ used: number, resetsAt: number } | null} */
export function tightest(limits) {
    const windows = (Array.isArray(limits) ? limits : []).filter(w => w && typeof w.used === "number")
        .map(w => ({ used: Math.max(0, Math.min(100, w.used)), resetsAt: Number(w.resetsAt) || 0 }));
    return windows.sort((a, b) => b.used - a.used)[0] || null;
}

/** @param {any} limits @param {number} now @param {(ms: number) => string} when @returns {string} */
export function limitLine(limits, now, when) {
    const w = tightest(limits);
    if (!w || (w.resetsAt && w.resetsAt <= now)) return "";
    if (w.used >= 100) return w.resetsAt ? "Used up until " + when(w.resetsAt) : "Used up";
    return Math.round(100 - w.used) + "% of your plan left";
}

/**
 * What went wrong in plain words, and the one thing to do about it.
 * @param {string} agent @param {string} reason @param {string} said  the vendor's own words
 * @param {number} resetsAt @param {(ms: number) => string} when
 * @returns {{ title: string, detail: string, action: string }}  action: sign-in · pick · retry
 */
export function trouble(agent, reason, said, resetsAt, when) {
    const name = nameOf(agent), tool = AGENTS[agent].update;
    const whole = String(said || "").replace(/\s+/g, " ").trim();
    const words = whole.length > 200 ? whole.slice(0, 199).replace(/\s+\S*$/, "") + "…" : whole;
    /** @type {(title: string, detail: string, action: string) => { title: string, detail: string, action: string }} */
    const say = (title, detail, action) => ({ title: title, detail: detail, action: action });
    switch (reason) {
    case "signed-out": return say("You're signed out of " + name, "Sign in, or let something else answer.", "sign-in");
    case "limit": return say(agent === "codex" ? "Your ChatGPT plan is used up" : /free/i.test(words) ? "OpenCode's free answers are used up" : "This model has reached its limit",
        (resetsAt ? "It starts again " + when(resetsAt) + "." : "It starts again later.") + " Something else can answer until then.", "pick");
    case "offline": return say(name + " can't be reached", "Check your connection, then send again.", "retry");
    case "busy": return say(name + " is busy", "Try again in a moment.", "retry");
    case "off": return say(name + " is turned off", "Turn it on in Settings, or let something else answer.", "pick");
    case "missing": return say(tool + " isn't installed any more", name === tool ? "Something else can answer." : name + " answers through it.", "pick");
    case "old": return say(tool + " needs an update", "This version can't answer here.", "pick");
    case "gone": return say(name + " doesn't offer this model right now", "Send again in a moment, or choose another one.", "pick");
    case "too-long": return say("This chat is too long for the model", "Start a new one, or choose another model.", "pick");
    case "picture": return say("That picture couldn't be read", "Edit your message, or attach it again.", "retry");
    case "stopped": return say(name + " stopped before it finished", "", "retry");
    default: return say(name + " couldn't answer", words, "retry");
    }
}

/** @param {string} text @param {string} q @returns {number} */
function rank(text, q) {
    const s = text.toLowerCase();
    if (s === q) return 0;
    if (s.indexOf(q) === 0) return 1;
    if (s.indexOf(q) >= 0) return 2;
    let j = 0;
    for (let i = 0; i < s.length && j < q.length; i++) if (s[i] === q[j]) j++;
    return j === q.length ? 3 : 9;
}

/**
 * The picker's online rows: each agent that can answer, its models once it has said them, a sign-in for one that
 * is signed out. Without a search, OpenCode shows its free models and the chosen one; the rest wait for a word.
 * @param {Found[]} found @param {Record<string, Offer>} offers @param {{ agent: string, model: string }} now @param {string} query
 * @returns {Row[]}
 */
export function pickerRows(found, offers, now, query) {
    const q = String(query || "").toLowerCase().trim();
    /** @type {Row[]} */
    const out = [];
    found.forEach(f => {
        const section = AGENTS[f.id].from, offer = offers[f.id];
        /** @type {(kind: string, m: Model | null, name: string, about: string) => Row} */
        const row = (kind, m, name, about) => ({ kind: kind, agent: f.id, id: m ? m.id : "", name: name, about: about, free: !!m && m.free, section: section });
        if (f.state === "signed-out") {
            if (!q || rank(section, q) < 9) out.push(row("sign-in", null, "Sign in to " + nameOf(f.id), "Opens a terminal, where " + AGENTS[f.id].update + " signs you in."));
            return;
        }
        if (f.state !== "ready") return;
        if (!offer) {
            if (!q || rank(section, q) < 9) out.push(row("agent", null, nameOf(f.id), f.id === "codex" ? "With the model it suggests" : "With a free model"));
            return;
        }
        const shown = q ? offer.models.map(m => ({ m: m, r: Math.min(rank(m.name, q), rank(m.via + " " + m.name, q) + 0.5) }))
                .filter(x => x.r < 9).sort((a, b) => a.r - b.r).slice(0, 40).map(x => x.m)
            : f.id === "opencode" ? offer.models.filter(m => m.free || (now.agent === f.id && now.model === m.id)) : offer.models;
        shown.forEach(m => out.push(row("model", m, m.name, m.free ? "Free" : m.via)));
        const more = offer.models.length - shown.length;
        if (!q && more > 0) out.push(row("more", null, more + (more === 1 ? " more model" : " more models"), "Type a name to find one."));
    });
    return out;
}

/** Whether picking `agent` sends words to somebody who hasn't had them yet. @param {any[]} messages @param {string} from @param {string} to @returns {boolean} */
export function movesWords(messages, from, to) { return known(to) && to !== from && (messages || []).length > 0; }
