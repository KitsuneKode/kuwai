// @ts-check

/**
 * @typedef {{
 *   installed?: boolean, running?: boolean, state?: string, engine?: string,
 *   backend?: string, gpu?: boolean, model_state?: string, unload_after?: number
 * }} VoxtypeInfo
 * @typedef {{ voxtype?: VoxtypeInfo }} DictationReport
 * @typedef {{ outcome: string, at?: number, chars?: number, limit?: boolean }} LastTake
 * @typedef {{ order?: string[], offline?: boolean }} CleanupSpec
 * @typedef {{ by_source?: Record<string, number>, rules?: number, pending_fixes?: number, pending_vocab?: number, vocab?: number }} LearningSpec
 * @typedef {{ p50?: number, p90?: number, n: number }} SpeedSpec
 * @typedef {{ rate?: number, n: number }} DeliveredSpec
 * @typedef {{ group?: string, text: string, keys?: string }} KeyEntry
 * @typedef {{ id: string, label: string, detail: string }} ChoiceItem
 * @typedef {{ id?: string, state?: string, in_use?: boolean, until?: number, p50?: number }} HealthSpec
 * @typedef {{ id: string, label: string, chip: string, tone: string, detail: string }} HealthChip
 */

/** @type {Record<string, string>} */
const ENGINES = { parakeet: "Parakeet", whisper: "Whisper", moonshine: "Moonshine", sensevoice: "SenseVoice", paraformer: "Paraformer", dolphin: "Dolphin", omnilingual: "Omnilingual", cohere: "Cohere", gguf: "GGUF", openvino: "OpenVINO" };
/** @type {Record<string, string>} */
const PROVIDERS = { local: "Ollama on this computer", groq: "Groq", groq2: "Groq (second key)", openrouter: "OpenRouter", opencode: "OpenCode", cerebras: "Cerebras" };
/** @type {[string, string, string][]} */
const SOURCES = [["seed", "built in", "built in"], ["auto", "learned by itself", "learned by itself"], ["user fix", "your fix", "your fixes"], ["accepted hint", "suggestion you accepted", "suggestions you accepted"], ["edit-watch", "from your edits", "from your edits"]];
/** @type {[string, string, string][]} */
const PILLS = [
    ["ticker", "Ticker", "The pill shows every take, dictation and commands: a line on the window's bottom edge with the newest words, then how it ended"],
    ["island", "Island", "In the island instead of the pill: status at the top, words in your field, or in the island where the field can't show them"],
    ["field", "Field", "The field shows the words; the pill at the bottom of the screen shows them only where the field can't"],
    ["words", "Words", "Every word in the pill at the bottom of the screen, the newest sliding in; for when words in the field are off"],
    ["status", "Status", "The field shows the words; the pill shows only the level and the time, and a caption on the window shows them where the field can't"]
];
/** @type {[string, string, string][]} */
const TARGETS = [
    ["ring", "Ring", "A thin ring around the take's window that breathes with your voice"],
    ["edge-glow", "Edge glow", "A glow just outside the take's window that moves with your voice, with a sweep while transcribing"],
    ["off", "Off", "No ring or glow around the take's window"]
];
/** @type {[string, string, string][]} */
const EDGES = [
    ["aurora", "Aurora", "A soft glow all round the window, with waves of colour that rise with your voice, like the ring's"],
    ["trace", "Line", "A thin line round the window's edge that ripples into a wave as you speak"],
    ["halo", "Wave", "A glow under the window and up its sides whose edge rises and falls with your voice"]
];
/** @type {Record<string, [string, string, string]>} */
const OUTCOMES = {
    ok: ["Delivered", "", "ok"],
    delivered: ["Delivered", "", "ok"],
    recovered: ["Kept for you", "Its window changed before it arrived; the bring-back key puts it where you are now", "warn"],
    clipboard_only: ["Copied, not typed", "The field didn't take it, so it went to the clipboard", "warn"],
    private_not_inserted: ["Not typed", "It was headed for a password field", "warn"],
    output_failed: ["Not typed", "Nothing reached the field", "bad"],
    failed: ["Not typed", "Nothing reached the field", "bad"],
    error: ["Not written out", "The engine stopped on it; restarting dictation may help", "bad"],
    no_speech: ["Nothing heard", "There was no speech in it", "quiet"],
    no_input: ["Silent microphone", "The microphone sent nothing; check the input in Sound", "warn"],
    too_short: ["Too short to keep", "A tap rather than a take", "quiet"],
    empty: ["No words", "It was heard, but no words came out", "quiet"],
    cancelled: ["Cancelled", "", "quiet"]
};

/** @param {unknown} n @returns {string} */
export function ms(n) {
    if (typeof n !== "number" || !isFinite(n) || n < 0) return "";
    if (n < 1000) return Math.round(n / 10) * 10 + " ms";
    return (Math.round(n / 100) / 10).toFixed(1) + " s";
}

/** @param {unknown} at @param {number} now @returns {string} */
export function ago(at, now) {
    if (typeof at !== "number" || !at) return "";
    const s = Math.max(0, Math.round((now - at) / 1000));
    if (s < 60) return "just now";
    if (s < 3600) return Math.round(s / 60) + " min ago";
    if (s < 86400) return Math.round(s / 3600) + " h ago";
    const d = Math.round(s / 86400);
    return d === 1 ? "yesterday" : d + " days ago";
}

/** @param {unknown} id @returns {string} */
export function engineName(id) {
    const s = String(id || "");
    return ENGINES[s] || (s ? s[0].toUpperCase() + s.slice(1) : "");
}

/** @param {DictationReport | null | undefined} report @param {unknown} [live] @returns {"missing" | "stopped" | "recording" | "transcribing" | "idle"} */
export function liveState(report, live) {
    const v = report && report.voxtype;
    if (!v || !v.installed) return "missing";
    const s = String(live || v.state || "");
    if (s === "streaming") return "recording";
    if (s === "recording" || s === "transcribing") return s;
    if (!v.running || s === "stopped") return "stopped";
    return "idle";
}

/** @param {DictationReport | null | undefined} report @param {unknown} [live] @returns {{ chip: string, detail: string, tone: string }} */
export function status(report, live) {
    const s = liveState(report, live);
    if (s === "missing") return { chip: "Not installed", detail: "The dictation engine isn't on this computer; the choices here appear once it is", tone: "off" };
    if (s === "stopped") return { chip: "Off", detail: "Dictation isn't running. It starts with your session; restarting it may help", tone: "bad" };
    if (s === "recording") return { chip: "Listening", detail: "Listening to a take now", tone: "busy" };
    if (s === "transcribing") return { chip: "Writing", detail: "Writing out what you said", tone: "busy" };
    return { chip: "Ready", detail: "Waiting for your key", tone: "ok" };
}

/** @param {VoxtypeInfo | null | undefined} v @returns {string} */
export function engine(v) {
    if (!v || !v.engine) return "";
    const name = engineName(v.engine);
    const b = String(v.backend || "");
    const how = b.match(/\(([^)]{1,24})\)/);
    if (v.gpu === true) return name + " on the graphics card" + (how ? " (" + how[1] + ")" : "");
    if (v.gpu === false) return name + " on the processor";
    return name;
}

/** @param {VoxtypeInfo | null | undefined} v @returns {string} */
export function model(v) {
    if (!v || !v.running) return "";
    const unload = v.unload_after || 0;
    const mins = Math.max(1, Math.round(unload / 60));
    if (v.model_state === "loaded") return unload > 0 ? "Ready in memory; set aside after " + mins + " min without a take" : "Ready in memory";
    if (v.model_state === "unloaded") return "Set aside to free memory; the next take loads it again";
    if (v.model_state === "on_demand") return "Loaded for each take, then set aside";
    return "";
}

/** @param {LastTake | null | undefined} last @param {number} now @returns {{ title: string, detail: string, tone: string }} */
export function lastTake(last, now) {
    if (!last || !OUTCOMES[last.outcome]) return { title: "", detail: "No take yet since dictation started", tone: "quiet" };
    const o = OUTCOMES[last.outcome];
    const when = ago(last.at, now);
    const chars = last.chars || 0;
    const size = (last.outcome === "ok" || last.outcome === "delivered") && chars > 0 ? (chars === 1 ? "1 character" : chars + " characters") : "";
    const head = [o[0] + (when ? " " + when : ""), size].filter(x => x).join(", ");
    const tail = [o[1], last.limit ? "It reached the longest take allowed" : ""].filter(x => x).join(". ");
    return { title: o[0], detail: head + (tail ? ". " + tail : ""), tone: o[2] };
}

/** @param {unknown} id @returns {string} */
export function providerName(id) {
    const s = String(id || "");
    return PROVIDERS[s] || (s ? s[0].toUpperCase() + s.slice(1) : "");
}

/** @type {Record<string, [string, string]>} */
const HEALTH_STATES = {
    "ready": ["Ready", "ok"], "no key": ["No key", "warn"], "out of quota": ["Out of quota", "warn"],
    "busy": ["Busy", "warn"], "resting": ["Resting", "warn"], "key refused": ["Key refused", "bad"],
    "no credit": ["No credit", "bad"], "out": ["Unavailable", "bad"], "not running": ["Not running", "bad"]
};
/** @type {Record<string, string>} */
const HEALTH_NAMES = { groq: "Groq", local: "Local" };

/** @param {number} at @returns {string} */
function clockAt(at) {
    const d = new Date(at * 1000);
    return String(d.getHours()).padStart(2, "0") + ":" + String(d.getMinutes()).padStart(2, "0");
}

/** @param {HealthSpec[] | null | undefined} list @param {number} nowMs @returns {HealthChip[]} */
export function health(list, nowMs) {
    /** @type {HealthChip[]} */
    const out = [];
    for (const id of ["groq", "local"]) {
        const h = (Array.isArray(list) ? list : []).find(x => x && x.id === id);
        const known = h && h.state ? HEALTH_STATES[h.state] : null;
        if (!h || !known) continue;
        const used = h.in_use === true;
        const tone = !used && known[1] !== "ok" ? "quiet" : known[1];
        const back = h.until && h.until * 1000 > nowMs ? "Back at " + clockAt(h.until) : "";
        const typical = h.p50 && h.p50 > 0 ? Math.round(h.p50) + " ms typical" : "";
        const detail = [used ? "" : "Not in use", back, typical].filter(x => x).join(" · ");
        out.push({ id, label: HEALTH_NAMES[id], chip: known[0], tone, detail });
    }
    return out;
}

/** @param {CleanupSpec | null | undefined} sh @returns {{ chain: string, where: string, local: boolean, offline: boolean }} */
export function cleanup(sh) {
    const order = sh && Array.isArray(sh.order) ? sh.order : [];
    if (!order.length) return { chain: "Words arrive as they were heard", where: "No service tidies them", local: true, offline: false };
    const local = order.every(p => p === "local");
    const chain = order.map(providerName).join(", then ");
    const where = local ? "On this computer: your words never leave it"
        : order[0] === "local" ? "This computer first; online services only when it can't"
        : order.includes("local") ? "Online first; this computer when they can't"
        : "Online: your words are sent to these services to be tidied";
    return { chain: chain, where: where, local: local, offline: !!(sh && sh.offline) };
}

/** @param {LearningSpec | null | undefined} l @returns {{ rules: string, pending: string, vocab: string, waiting: number }} */
export function learning(l) {
    if (!l) return { rules: "", pending: "", vocab: "", waiting: 0 };
    const parts = SOURCES.map(([k, one, many]) => (l.by_source && l.by_source[k] > 0 ? l.by_source[k] + " " + (l.by_source[k] === 1 ? one : many) : "")).filter(x => x);
    const n = l.rules || 0;
    const rules = n === 0 ? "None yet: fixes you teach it show up here" : (n === 1 ? "1 correction" : n + " corrections") + (parts.length ? ": " + parts.join(", ") : "");
    const waiting = (l.pending_fixes || 0) + (l.pending_vocab || 0);
    const pending = waiting === 0 ? "Nothing waits for you" : waiting === 1 ? "1 suggestion waits for you" : waiting + " suggestions wait for you";
    const vocabN = l.vocab || 0;
    const vocab = vocabN > 0 ? (vocabN === 1 ? "1 word" : vocabN + " words") + " it listens out for" : "No words of your own yet";
    return { rules: rules, pending: pending, vocab: vocab, waiting: waiting };
}

/** @param {SpeedSpec | null | undefined} s @returns {{ value: string, detail: string }} */
export function speed(s) {
    if (!s || typeof s.p50 !== "number") return { value: "", detail: "Measured after a few dictations" };
    return { value: ms(s.p50), detail: "Half of takes within " + ms(s.p50) + ", nine in ten within " + ms(s.p90) + ", over the last " + s.n + " takes" };
}

/** @param {DeliveredSpec | null | undefined} d @returns {{ value: string, detail: string }} */
export function delivered(d) {
    if (!d || typeof d.rate !== "number") return { value: "", detail: "Measured after a few dictations" };
    const pct = Math.round(d.rate * 100);
    return { value: pct + " %", detail: Math.round(d.rate * d.n) + " of the last " + d.n + " takes reached their field" };
}

/** @param {number[]} values @param {unknown} current @param {(n: number) => string} label @returns {{ id: string, label: string }[]} */
export function options(values, current, label) {
    const list = values.slice();
    if (typeof current === "number" && list.indexOf(current) < 0) list.push(current);
    return list.sort((a, b) => a - b).map(n => ({ id: String(n), label: n === 0 ? "Off" : label(n) }));
}

/** @param {(KeyEntry | null | undefined)[] | null | undefined} entries @returns {{ text: string, chords: string[] }[]} */
export function keys(entries) {
    /** @type {{ text: string, chords: string[] }[]} */
    const rows = [];
    for (const e of Array.isArray(entries) ? entries : []) {
        if (!e || e.group !== "Dictation") continue;
        const row = rows.find(r => r.text === e.text);
        if (row) { if (e.keys) row.chords.push(e.keys); }
        else rows.push({ text: e.text, chords: e.keys ? [e.keys] : [] });
    }
    return rows;
}

/** @param {[string, string, string][]} list @param {unknown[] | null | undefined} allowed @returns {ChoiceItem[]} */
function choicesFrom(list, allowed) {
    const ids = Array.isArray(allowed) ? allowed.map(String) : [];
    const known = list.filter(p => ids.includes(p[0]));
    /** @type {[string, string, string][]} */
    const more = ids.filter(id => id && !list.some(p => p[0] === id)).map(id => [id, id[0].toUpperCase() + id.slice(1), ""]);
    return known.concat(more).map(p => ({ id: p[0], label: p[1], detail: p[2] }));
}

/** @param {unknown[] | null | undefined} allowed @returns {ChoiceItem[]} */
export function pillChoices(allowed) {
    return choicesFrom(PILLS, allowed);
}

/** @param {ChoiceItem[] | null | undefined} choices @param {string} current @returns {string} */
export function pillDetail(choices, current) {
    const c = (choices || []).find(x => x.id === current);
    return c ? c.detail : "";
}

/** @param {unknown[] | null | undefined} allowed @returns {ChoiceItem[]} */
export function targetChoices(allowed) {
    return choicesFrom(TARGETS, allowed);
}

/** @param {unknown[] | null | undefined} allowed @returns {ChoiceItem[]} */
export function edgeChoices(allowed) {
    return choicesFrom(EDGES, allowed);
}

/** @param {ChoiceItem[] | null | undefined} choices @param {string} current @returns {string} */
export function targetDetail(choices, current) {
    const c = (choices || []).find(x => x.id === current);
    return c ? c.detail : "";
}
