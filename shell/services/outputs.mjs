// @ts-check

/**
 * @typedef {"ask" | "switch" | "never"} OutputPolicy
 * @typedef {"speaker" | "headphones" | "earbuds" | "car" | "tv" | "hearing-aid"} DeviceForm
 * @typedef {{ onConnect: OutputPolicy, eq: string, limit: number, volume: number | null }} OutputDefaults
 * @typedef {{
 *   title: string, kind: string, onConnect: string, eq: string,
 *   limit: number, volume: number | null, seen: number,
 *   started?: number, detail?: string, worn?: string, form?: DeviceForm,
 *   warnedAt?: number
 * }} OutputRecord
 * @typedef {{ version: number, order: string[], devices: Record<string, OutputRecord>, appRoutes?: Record<string, string> }} OutputStore
 * @typedef {{
 *   name: string, kind?: string, title?: string, detail?: string,
 *   volume?: number, codec?: string, seen?: number, glyph?: string,
 *   image?: string, address?: string, profile?: string,
 *   form?: DeviceForm, jack?: boolean, art?: string, names?: unknown[],
 *   formFactor?: string, btIcon?: string, sampleRate?: number, sampleFormat?: string
 * }} OutputDevice
 * @typedef {{ readable?: boolean, running?: boolean, unit?: boolean, presets?: string[], sinks?: Record<string, { eq?: string | null, legacy?: string | null, route?: string, routes?: string[], sampleRate?: number, sampleFormat?: string, card?: string, activeProfile?: string, a2dpProfile?: string }>, clock?: { rate?: number, allowedRates?: number[], forceRate?: number, mode?: string }, btAutoswitch?: boolean | null } | null | undefined} EqReport
 * @typedef {{
 *   name: string, index: number, present: boolean, known: boolean, kind: string,
 *   title: string, detail: string, onConnect: string, eq: string, limit: number,
 *   volume: number | null, started: number | null, seen: number, codec: string,
 *   form: DeviceForm, worn: boolean, icon: string, sampleRate: number, sampleFormat: string
 * }} OutputRow
 * @typedef {{
 *   prev?: string, next?: string, behind?: string, intent?: string, intentAt?: number,
 *   now: number, freshAt?: Record<string, number>, store: OutputStore, kind?: string,
 *   present?: string[], hand?: HandPick | null
 * }} GuardCtx
 * @typedef {{ name: string, over: string[] }} HandPick
 * @typedef {{ name?: string, address?: string, title?: string, kind?: string, at: number }} GoneDevice
 * @typedef {{ name?: string, playing?: boolean, paused?: boolean, stoppedAt?: number }} PlayerState
 */

export const VERSION = 1;
export const FLAT = "No effects";
export const STARTER_PRESETS = Object.freeze(["Warm", "Vocal", "Bass", "Bright"]);
export const POLICIES = ["ask", "switch", "never"];
export const LIMITS = [0, 0.5, 0.7, 0.85];
export const SAFE_DEFAULT = 0.3;
export const FRESH_MS = 6000;
export const INTENT_MS = 5000;
/** @type {readonly DeviceForm[]} */
export const DEVICE_TYPES = Object.freeze(["speaker", "headphones", "earbuds", "car", "tv", "hearing-aid"]);
/** @type {Record<DeviceForm, string>} */
export const DEVICE_ICONS = Object.freeze({
    speaker: "speaker-high",
    headphones: "headphones",
    earbuds: "ear",
    car: "car",
    tv: "television",
    "hearing-aid": "ear"
});
/** @type {Record<DeviceForm, string>} */
export const DEVICE_LABELS = Object.freeze({
    speaker: "Speaker",
    headphones: "Headphones",
    earbuds: "Earbuds",
    car: "Car",
    tv: "TV",
    "hearing-aid": "Hearing aid"
});
/** @type {Record<string, number>} */
export const RANKS = { usb: 0, bluetooth: 1, other: 2, builtin: 3, hdmi: 4 };
export const MAKERS = ["Kiwi Ears", "Audio-Technica", "Sennheiser", "Soundcore", "Moondrop", "Truthear", "JadeAudio", "Samsung", "OnePlus",
                       "Xiaomi", "Nothing", "Google", "Realme", "Anker", "Jabra", "Apple", "Beats", "Sony", "Bose", "FiiO", "JBL", "7Hz", "BOYA"];
/** @type {Record<string, string>} */
const CODECS = { sbc: "SBC", sbc_xq: "SBC XQ", aac: "AAC", aac_eld: "AAC-ELD", aptx: "aptX", aptx_hd: "aptX HD", aptx_ll: "aptX LL",
                 ldac: "LDAC", lc3: "LC3", lc3plus_h3: "LC3plus", opus_05: "Opus", opus_g: "Opus", faststream: "FastStream", msbc: "mSBC", cvsd: "CVSD" };

/** @returns {OutputStore} */
export function empty() {
    return { version: VERSION, order: [], devices: {}, appRoutes: {} };
}

/** @param {unknown} t @returns {string} */
export function short(t) {
    const s = String(t || "");
    for (const m of MAKERS) if (s.toLowerCase().startsWith(m.toLowerCase() + " ") && s.length > m.length + 1) return s.slice(m.length + 1);
    return s;
}

/** @param {unknown} name @returns {boolean} */
export function isEffects(name) {
    return /^(easyeffects_|ee_)/.test(String(name || ""));
}

/** @param {Record<string, unknown> | null | undefined} props @param {unknown} [name] @returns {"bluetooth" | "hdmi" | "usb" | "builtin" | "other"} */
export function kindOf(props, name) {
    const p = props || {};
    const n = String(name || p["node.name"] || "");
    if (p["device.api"] === "bluez5" || p["api.bluez5.address"] || /^bluez_output\./.test(n)) return "bluetooth";
    if (/hdmi|displayport/i.test(String(p["device.profile.name"] || "")) || /\.hdmi-/.test(n)) return "hdmi";
    if (p["device.bus"] === "usb" || /^alsa_output\.usb-/.test(n)) return "usb";
    if (/iec958/i.test(String(p["device.profile.name"] || ""))) return "hdmi";
    if (p["device.bus"] === "pci" || p["device.form-factor"] === "internal" || /^alsa_output\.pci-/.test(n)) return "builtin";
    return "other";
}

/** @type {[DeviceForm, RegExp][]} */
const SOUND_NAMES = [
    ["hearing-aid", /hearing ?aid|cochlear|oticon|phonak|signia|starkey|widex|resound/i],
    ["car", /\bcar\b|carplay|android auto|handsfree ?car|uconnect|mbux|car ?audio|car ?stereo|\btoyota\b|\bhonda\b|\bford sync\b|\btesla\b/i],
    ["tv", /\btv\b|television|bravia|webos|oled\d|qled|roku|chromecast|fire ?tv/i],
    ["speaker", /\bspeakers?\b|sound ?bar|\bboost\b|\bflip ?\d|\bcharge ?\d|\bclip ?\d|\bgo ?\d\b|partybox|soundlink|\bsrs-|boom|homepod|\bsonos|\becho\b|\bnest\b|subwoofer|receiver|studio ?monitor/i],
    ["earbuds", /buds|\bpods\b|airpods(?! max)|\bwf-|\btws\b|liberty|\biems?\b|earphone|in-ear|\bear ?\(|neckband|airdopes|freebuds|elite \d/i],
    ["headphones", /headphone|headset|airpods max|\bwh-|quietcomfort|\bqc ?\d|\blife q|\bspace (one|q)|momentum|fiio|audiocular|qudelix|\bdac\b/i]
];
export const WORN = ["iem", "earbuds", "headphones", "hearing-aid"];

/** @param {unknown} value @returns {value is DeviceForm} */
export function isDeviceType(value) {
    return typeof value === "string" && DEVICE_TYPES.indexOf(/** @type {DeviceForm} */ (value)) >= 0;
}

/** @param {unknown} form @returns {boolean} */
export function isWornForm(form) {
    return typeof form === "string" && WORN.indexOf(form) >= 0;
}

/** @param {unknown} text @returns {DeviceForm | ""} */
export function soundKind(text) {
    const s = String(text || "");
    for (const [kind, re] of SOUND_NAMES) if (re.test(s)) return kind;
    return "";
}

/** @param {unknown} art @returns {DeviceForm | ""} */
function artForm(art) {
    const a = String(art || "").toLowerCase();
    if (a === "iem" || a === "earbuds") return "earbuds";
    if (a === "headphones" || a === "headset") return "headphones";
    if (a === "hearing-aid") return "hearing-aid";
    if (a === "car") return "car";
    if (a === "tv" || a === "display") return "tv";
    if (a === "speaker") return "speaker";
    return "";
}

/**
 * @param {{ kind?: string, names?: unknown[], art?: string, jack?: boolean, said?: string, form?: string, formFactor?: string, icon?: string }} d
 * @returns {DeviceForm}
 */
export function deviceType({ kind = "", names = [], art = "", jack = false, said = "", form = "", formFactor = "", icon = "" } = {}) {
    if (isDeviceType(form)) {
        if (said === "speaker" && isWornForm(form)) return "speaker";
        if (said === "worn" && !isWornForm(form)) return "headphones";
        return form;
    }
    const detected = soundKind(names.filter(n => n).concat(icon ? [icon] : []).join(" "));
    if (said === "speaker") return detected === "tv" || detected === "car" ? detected : "speaker";
    if (said === "worn") return isWornForm(detected) ? /** @type {DeviceForm} */ (detected) : (artForm(art) && isWornForm(artForm(art)) ? /** @type {DeviceForm} */ (artForm(art)) : "headphones");
    const af = artForm(art);
    if (af) return af;
    if (kind === "hdmi") return "tv";
    if (kind === "builtin") return jack ? "headphones" : "speaker";
    if (detected) return detected;
    const ff = String(formFactor || "").toLowerCase();
    if (ff === "car") return "car";
    if (ff === "tv") return "tv";
    if (ff === "headphone" || ff === "headphones" || ff === "headset" || ff === "hands-free") return "headphones";
    return "speaker";
}

/**
 * @param {{ kind?: string, names?: unknown[], art?: string, jack?: boolean, said?: string, form?: string, formFactor?: string, icon?: string }} d
 * @returns {boolean}
 */
export function wornOnEars({ kind = "", names = [], art = "", jack = false, said = "", form = "", formFactor = "", icon = "" } = {}) {
    if (said) return said === "worn";
    if (isDeviceType(form)) return isWornForm(form);
    if (kind === "hdmi") return false;
    if (kind === "builtin") return jack;
    if (art) return WORN.indexOf(art) >= 0;
    const detected = soundKind(names.filter(n => n).concat(icon ? [icon] : []).join(" "));
    if (detected) return WORN.indexOf(detected) >= 0;
    const ff = String(formFactor || "").toLowerCase();
    return ff === "headphone" || ff === "headphones" || ff === "headset";
}

/** @param {unknown} form @returns {string} */
export function deviceIcon(form) {
    const key = isDeviceType(form) ? form : "speaker";
    return DEVICE_ICONS[key];
}

/** @param {unknown} form @returns {string} */
export function deviceLabel(form) {
    const key = isDeviceType(form) ? form : "speaker";
    return DEVICE_LABELS[key];
}

/** @returns {{ id: DeviceForm, label: string }[]} */
export function deviceTypeChoices() {
    return DEVICE_TYPES.map(id => ({ id, label: DEVICE_LABELS[id] }));
}

/**
 * @param {unknown} raw
 * @param {{ kind?: string, jack?: boolean, nick?: string, monitor?: string }} [opts]
 * @returns {string}
 */
export function cleanDeviceName(raw, opts) {
    const o = opts || {};
    if (o.kind === "builtin") return o.jack ? "Headphone Jack" : "Built-in Speakers";
    if (o.kind === "hdmi") {
        const mon = String(o.monitor || "").trim();
        if (mon) return mon;
    }
    const base = String(o.nick || raw || "").trim();
    if (!base || /^easyeffects_/i.test(base) || /^easy ?effects/i.test(base)) return o.kind === "hdmi" ? "Display Audio" : "Output";
    if (/^(built-in audio|family \w+.*hd audio|alc\d+|sof-hda-dsp|hda intel)/i.test(base)) {
        return o.kind === "hdmi" ? "Display Audio" : (o.jack ? "Headphone Jack" : "Built-in Speakers");
    }
    let clean = base
        .replace(/\b(High Definition|HD) Audio Controller\b/gi, "")
        .replace(/\s*\((HDMI|DisplayPort|IEC958)[^)]*\)\s*/gi, " ")
        .replace(/\s+(Analog|Digital|Pro Audio|Multichannel|IEC958|HDMI|DisplayPort)(\s+\d+)?(\s+(Stereo|Mono|Input|Output|Surround [0-9.]+))?$/i, "")
        .replace(/\s+(Stereo|Mono|Output|Input)$/i, "")
        .replace(/\s{2,}/g, " ")
        .trim();
    if (!clean || /^(ga|gm|gp|tu|ad|navi|ellesmere|baffin|renoir|cezanne|rembrandt|phoenix)\d*\b/i.test(clean)) {
        return o.kind === "hdmi" ? "Display Audio" : base;
    }
    return clean;
}

/**
 * @param {unknown} raw
 * @param {{ internal?: boolean, jack?: boolean, jackName?: string }} [opts]
 * @returns {string}
 */
export function cleanMicName(raw, opts) {
    const o = opts || {};
    if (o.jack) return String(o.jackName || "Jack microphone").trim() || "Jack microphone";
    const s = String(raw || "").trim();
    if (!s || /^easyeffects_source$/i.test(s) || /^kuwai_dictation_mic$/i.test(s)) return "Microphone";
    if (o.internal || /^(built-in audio|family \w+.*hd audio|alc\d+|sof-hda-dsp|hda intel)/i.test(s)) return "Built-in Microphone";
    const clean = s
        .replace(/\s+(Analog|Digital|Pro Audio|Multichannel)(\s+(Stereo|Mono|Input|Surround [0-9.]+))?$/i, "")
        .replace(/\s+(Mono|Stereo|Input)$/i, "")
        .replace(/\s{2,}/g, " ")
        .trim();
    return clean || s;
}

/** @param {string | undefined} kind @returns {number} */
export function rank(kind) {
    return kind && Object.prototype.hasOwnProperty.call(RANKS, kind) ? RANKS[kind] : RANKS.other;
}

/** @param {unknown} codec @returns {string} */
export function codecLabel(codec) {
    const c = String(codec || "").toLowerCase();
    if (!c) return "";
    return CODECS[c] || c.toUpperCase();
}

/** @param {string} kind @returns {OutputDefaults} */
export function defaults(kind) {
    return { onConnect: kind === "hdmi" ? "never" : "ask", eq: "", limit: 0, volume: null };
}

/** @param {unknown} v @returns {number} */
function clamp01(v) {
    return Math.max(0, Math.min(1, Number(v) || 0));
}

/** @param {unknown} v @returns {number} */
function round2(v) {
    return Math.round(clamp01(v) * 100) / 100;
}

/** @param {string} name @param {Record<string, unknown> | null | undefined} r @returns {OutputRecord | null} */
function cleanRecord(name, r) {
    if (!r || typeof r !== "object") return null;
    const kind = /^alsa_output\.usb-.*\.iec958/.test(name) ? "usb" : typeof r.kind === "string" && Object.prototype.hasOwnProperty.call(RANKS, r.kind) ? r.kind : "other";
    const d = defaults(kind);
    /** @type {OutputRecord} */
    const out = {
        title: typeof r.title === "string" ? r.title.slice(0, 120) : name,
        kind: kind,
        onConnect: typeof r.onConnect === "string" && POLICIES.indexOf(r.onConnect) >= 0 ? r.onConnect : d.onConnect,
        eq: typeof r.eq === "string" && validPreset(r.eq) ? r.eq : d.eq,
        limit: typeof r.limit === "number" && r.limit > 0 && r.limit <= 1 ? round2(r.limit) : 0,
        volume: typeof r.volume === "number" && Number.isFinite(r.volume) ? round2(r.volume) : null,
        seen: typeof r.seen === "number" && Number.isFinite(r.seen) ? r.seen : 0
    };
    if (typeof r.started === "number" && Number.isFinite(r.started)) out.started = round2(r.started);
    if (typeof r.detail === "string" && r.detail) out.detail = r.detail.slice(0, 120);
    if (r.worn === "worn" || r.worn === "speaker") out.worn = r.worn;
    if (isDeviceType(r.form)) out.form = r.form;
    if (typeof r.warnedAt === "number" && Number.isFinite(r.warnedAt) && r.warnedAt > 0) out.warnedAt = Math.round(r.warnedAt);
    return out;
}

/** @param {unknown} name @returns {name is string} */
export function validName(name) {
    return typeof name === "string" && name !== "auto_null" && name.length > 0 && name.length <= 256 && !/[\/\0\n]/.test(name) && !isEffects(name);
}

/** @param {unknown} p @returns {p is string} */
export function validPreset(p) {
    return typeof p === "string" && p.length <= 128 && !/[\/\0\n\\]/.test(p) && !/^\./.test(p);
}

/** @param {string} text @returns {OutputStore} */
export function parse(text) {
    let doc = null;
    try { doc = JSON.parse(text); } catch (e) { return empty(); }
    if (!doc || typeof doc !== "object" || Array.isArray(doc)) return empty();
    const out = empty();
    const devs = doc.devices && typeof doc.devices === "object" && !Array.isArray(doc.devices) ? doc.devices : {};
    for (const name of Object.keys(devs)) {
        if (!validName(name)) continue;
        const r = cleanRecord(name, devs[name]);
        if (r) out.devices[name] = r;
    }
    const order = Array.isArray(doc.order) ? doc.order : [];
    for (const n of order) if (out.devices[n] && out.order.indexOf(n) < 0) out.order.push(n);
    for (const n of Object.keys(out.devices)) if (out.order.indexOf(n) < 0) out.order = insertByRank(out, out.order, n, out.devices[n].kind);
    const routes = doc.appRoutes && typeof doc.appRoutes === "object" && !Array.isArray(doc.appRoutes) ? doc.appRoutes : {};
    /** @type {Record<string, string>} */
    const cleanRoutes = {};
    for (const app of Object.keys(routes)) {
        const key = normalizeAppKey(app);
        const sink = routes[app];
        if (key && validName(sink)) cleanRoutes[key] = sink;
    }
    out.appRoutes = cleanRoutes;
    return out;
}

/** @param {OutputStore} store @returns {string} */
export function serialize(store) {
    /** @type {{ version: number, order: string[], devices: Record<string, OutputRecord>, appRoutes?: Record<string, string> }} */
    const payload = { version: VERSION, order: store.order, devices: store.devices };
    if (store.appRoutes && Object.keys(store.appRoutes).length > 0) payload.appRoutes = store.appRoutes;
    return JSON.stringify(payload, null, 2) + "\n";
}

/** @param {OutputStore} store @returns {OutputStore} */
function copy(store) {
    /** @type {Record<string, OutputRecord>} */
    const devices = {};
    for (const k of Object.keys(store.devices || {})) devices[k] = Object.assign({}, store.devices[k]);
    return { version: VERSION, order: (store.order || []).slice(), devices: devices, appRoutes: Object.assign({}, store.appRoutes || {}) };
}

/** @param {{ devices: Record<string, { kind?: string }> }} store @param {string[]} order @param {string} name @param {string} kind @returns {string[]} */
function insertByRank(store, order, name, kind) {
    const r = rank(kind);
    const at = order.findIndex(n => rank((store.devices[n] || {}).kind) > r);
    const out = order.filter(n => n !== name);
    if (at < 0) out.push(name);
    else out.splice(Math.min(at, out.length), 0, name);
    return out;
}

/** @param {OutputStore} store @param {string} name @param {string} [kind] @returns {string} */
export function policy(store, name, kind) {
    const r = store.devices[name];
    return r ? r.onConnect : defaults(kind || "other").onConnect;
}

/** @param {OutputStore} store @param {OutputDevice} dev @param {number} now @param {string | null} [eqFound] @returns {OutputStore} */
export function adopt(store, dev, now, eqFound) {
    const s = copy(store);
    if (!validName(dev.name)) return s;
    const was = s.devices[dev.name];
    const kind = dev.kind || "other";
    const d = defaults(kind);
    /** @type {OutputRecord} */
    const rec = was ? Object.assign({}, was) : {
        title: dev.title || dev.name, kind: kind, onConnect: d.onConnect,
        eq: typeof eqFound === "string" && validPreset(eqFound) ? eqFound : d.eq, limit: 0, volume: null, seen: now
    };
    rec.title = dev.title || rec.title;
    rec.kind = dev.kind || rec.kind;
    if (dev.detail) rec.detail = String(dev.detail).slice(0, 120);
    rec.seen = now;
    s.devices[dev.name] = rec;
    if (s.order.indexOf(dev.name) < 0) s.order = insertByRank(s, s.order, dev.name, rec.kind);
    return s;
}

/** @param {OutputStore} store @param {OutputDevice} dev @param {number} now @param {number} [safe] @param {string | null} [eqFound] @returns {{ store: OutputStore, volume: number | null, action: "switch" | "none" | "ask", isNew: boolean }} */
export function appear(store, dev, now, safe, eqFound) {
    const known = !!store.devices[dev.name];
    const s = adopt(store, dev, now, eqFound);
    const rec = s.devices[dev.name];
    if (!rec) return { store: s, volume: null, action: "none", isNew: false };
    const level = typeof safe === "number" && safe > 0 ? safe : SAFE_DEFAULT;
    let volume = null;
    if (!known && typeof dev.volume === "number" && dev.volume > level + 0.005) { volume = round2(level); rec.started = volume; }
    if (rec.limit > 0) {
        const v = volume === null ? dev.volume : volume;
        if (typeof v === "number" && v > rec.limit + 0.005) volume = rec.limit;
    }
    const action = rec.onConnect === "switch" ? "switch" : rec.onConnect === "never" ? "none" : "ask";
    return { store: s, volume: volume, action: action, isNew: !known };
}

/** @param {GuardCtx} ctx @returns {"accept" | "behind" | "revert"} */
export function guard(ctx) {
    const prev = ctx.prev || "", next = ctx.next || "";
    if (!next || next === prev) return "accept";
    if (isEffects(next)) return ctx.behind && ctx.behind !== next ? "behind" : "accept";
    if (ctx.intent === next && ctx.now - (ctx.intentAt || 0) < INTENT_MS) return "accept";
    const at = (ctx.freshAt || {})[next];
    if (!(typeof at === "number" && ctx.now - at < FRESH_MS)) return "accept";
    if (!prev || (ctx.present || []).indexOf(prev) < 0) return "accept";
    const wins = contest(ctx.store, prev, next, ctx.hand);
    if (wins) return wins === "next" ? "accept" : "revert";
    return policy(ctx.store, next, ctx.kind) === "switch" ? "accept" : "revert";
}

/** @param {string} name @returns {string} */
export function bluetoothKey(name) {
    return kindOf({}, name) === "bluetooth" ? String(name).replace(/\.[^.]*$/, "") : "";
}

/** @param {OutputStore} store @param {string} current @param {string} next @param {HandPick | null} [hand] @returns {"" | "current" | "next"} */
export function contest(store, current, next, hand) {
    const a = bluetoothKey(current), b = bluetoothKey(next);
    if (!a || !b || a === b) return "";
    if (policy(store, next, "bluetooth") === "never") return "current";
    if (hand && hand.name === current && hand.over.indexOf(b) >= 0) return "current";
    const i = store.order.indexOf(current), j = store.order.indexOf(next);
    return j >= 0 && (i < 0 || j < i) ? "next" : "current";
}

/** @param {string} name @param {string[]} present @returns {HandPick | null} */
export function handPick(name, present) {
    const own = bluetoothKey(name);
    if (!own) return null;
    return { name: name, over: (present || []).map(bluetoothKey).filter(k => k && k !== own) };
}

/** @param {{ armed?: boolean, inUse?: string, liveDefault?: string, configured?: string, present?: string[] } | null | undefined} ctx @returns {string} */
export function anchor(ctx) {
    const c = ctx || {};
    if (!c.armed || !c.inUse || isEffects(c.inUse)) return "";
    if (c.liveDefault !== c.inUse || c.configured === c.inUse) return "";
    if ((c.present || []).indexOf(c.inUse) < 0) return "";
    return c.inUse;
}

/** @param {EqReport} report @param {string} name @param {boolean} isNew @returns {boolean} */
export function needsFlat(report, name, isNew) {
    const st = ((report || {}).sinks || {})[name];
    return !!isNew && !!(report && report.readable) && !!st && st.eq === null && st.legacy === null;
}

/** @param {OutputStore} store @param {string} gone @param {(OutputDevice | null | undefined)[] | null | undefined} present @returns {string | null} */
export function fallback(store, gone, present) {
    const here = (present || []).filter(/** @type {(p: OutputDevice | null | undefined) => p is OutputDevice} */ (p => !!p && p.name !== gone && !isEffects(p.name)));
    if (!here.length) return null;
    const rows = ordered(store, here).filter(r => r.present);
    const allowed = rows.filter(r => r.onConnect !== "never");
    const pick = (allowed.length ? allowed : rows)[0];
    return pick ? pick.name : null;
}

/** @param {EqReport} report @param {string} name @returns {string | null} */
export function autoloadEq(report, name) {
    const st = ((report || {}).sinks || {})[name];
    if (!st || typeof st.eq !== "string") return null;
    return st.eq === FLAT ? "" : st.eq;
}

/** @param {OutputStore} store @param {(OutputDevice | null | undefined)[] | null | undefined} present @param {EqReport} [report] @returns {OutputRow[]} */
export function ordered(store, present, report) {
    /** @type {Record<string, OutputDevice>} */
    const live = {};
    for (const p of present || []) if (p && validName(p.name)) live[p.name] = p;
    let order = (store.order || []).filter(n => store.devices[n]);
    /** @type {{ devices: Record<string, { kind?: string }> }} */
    const temp = { devices: Object.assign({}, store.devices) };
    for (const n of Object.keys(live)) if (!temp.devices[n]) temp.devices[n] = { kind: live[n].kind || "other" };
    for (const n of Object.keys(live)) if (order.indexOf(n) < 0) order = insertByRank(temp, order, n, temp.devices[n].kind || "other");
    return order.map((n, i) => {
        const r = store.devices[n] || null;
        const p = live[n] || null;
        const kind = (p && p.kind) || (r && r.kind) || "other";
        const d = defaults(kind);
        const eqAuto = p ? autoloadEq(report, n) : null;
        const sinkInfo = p && report && report.sinks ? report.sinks[n] : null;
        const title = (p && p.title) || (r && r.title) || n;
        const form = deviceType({
            kind,
            names: p && Array.isArray(p.names) ? p.names : [title, n],
            art: p ? p.art || "" : "",
            jack: !!(p && p.jack),
            said: r ? r.worn || "" : "",
            form: r && r.form ? r.form : (p && p.form ? p.form : ""),
            formFactor: p ? p.formFactor || "" : "",
            icon: p ? p.btIcon || "" : ""
        });
        const worn = wornOnEars({
            kind,
            names: p && Array.isArray(p.names) ? p.names : [title, n],
            art: p ? p.art || "" : "",
            jack: !!(p && p.jack),
            said: r ? r.worn || "" : "",
            form: r && r.form ? r.form : "",
            formFactor: p ? p.formFactor || "" : "",
            icon: p ? p.btIcon || "" : ""
        });
        return {
            name: n, index: i, present: !!p, known: !!r, kind: kind,
            title: title,
            detail: (p && p.detail) || (r && r.detail) || "",
            onConnect: r ? r.onConnect : d.onConnect,
            eq: eqAuto !== null ? eqAuto : r ? r.eq : d.eq,
            limit: r ? r.limit : 0,
            volume: p && typeof p.volume === "number" ? round2(p.volume) : r ? r.volume : null,
            started: r && typeof r.started === "number" ? r.started : null,
            seen: r ? r.seen : 0,
            codec: p ? codecLabel(p.codec) : "",
            form: form,
            worn: worn,
            icon: deviceIcon(form),
            sampleRate: (p && typeof p.sampleRate === "number" ? p.sampleRate : 0) || (sinkInfo && typeof sinkInfo.sampleRate === "number" ? sinkInfo.sampleRate : 0),
            sampleFormat: (p && p.sampleFormat) || (sinkInfo && sinkInfo.sampleFormat) || ""
        };
    });
}

/** @param {OutputStore} store @param {OutputDevice[] | null | undefined} present @param {string} name @param {number} delta @returns {OutputStore} */
export function move(store, present, name, delta) {
    const names = ordered(store, present).map(r => r.name);
    const i = names.indexOf(name);
    const j = i + delta;
    if (i < 0 || j < 0 || j >= names.length) return store;
    const s = copy(store);
    for (const p of present || []) if (!s.devices[p.name] && validName(p.name)) s.devices[p.name] = Object.assign({ title: p.title || p.name, kind: p.kind || "other", seen: 0 }, defaults(p.kind || "other"));
    names.splice(i, 1);
    names.splice(j, 0, name);
    s.order = names.filter(n => s.devices[n]);
    return s;
}

/** @param {OutputStore} store @param {OutputDevice[] | null | undefined} present @param {string} name @param {number} delta @returns {OutputStore} */
export function moveBluetooth(store, present, name, delta) {
    const rows = ordered(store, present);
    const own = rows.filter(r => r.kind === "bluetooth").map(r => r.name);
    const other = own[own.indexOf(name) + delta];
    if (own.indexOf(name) < 0 || !other) return store;
    const s = copy(store);
    s.order = rows.map(r => r.name === name ? other : r.name === other ? name : r.name).filter(n => s.devices[n]);
    return s;
}

/** @param {OutputStore} store @param {OutputDevice | null | undefined} dev @param {string} field @param {unknown} value @returns {OutputStore} */
export function setField(store, dev, field, value) {
    const name = dev && dev.name;
    if (!validName(name)) return store;
    if (field === "onConnect" && (typeof value !== "string" || POLICIES.indexOf(value) < 0)) return store;
    if (field === "eq" && !validPreset(value)) return store;
    if (field === "limit" && !(typeof value === "number" && value >= 0 && value <= 1)) return store;
    if (field === "worn" && value !== "worn" && value !== "speaker") return store;
    if (field === "form" && !isDeviceType(value)) return store;
    if (field === "warnedAt" && !(typeof value === "number" && Number.isFinite(value) && value >= 0)) return store;
    if (["onConnect", "eq", "limit", "worn", "form", "warnedAt"].indexOf(field) < 0) return store;
    const s = store.devices[name] ? copy(store) : adopt(store, { name: name, kind: (dev && dev.kind) || "other", title: (dev && dev.title) || name }, (dev && dev.seen) || 0);
    if (field === "onConnect" && typeof value === "string") s.devices[name].onConnect = value;
    else if (field === "eq" && typeof value === "string") s.devices[name].eq = value;
    else if (field === "limit" && typeof value === "number") s.devices[name].limit = round2(value);
    else if (field === "worn" && typeof value === "string") {
        s.devices[name].worn = value;
        if (value === "speaker" && (!s.devices[name].form || isWornForm(s.devices[name].form))) s.devices[name].form = "speaker";
        else if (value === "worn" && s.devices[name].form && !isWornForm(s.devices[name].form)) delete s.devices[name].form;
    } else if (field === "form" && isDeviceType(value)) {
        s.devices[name].form = value;
        s.devices[name].worn = isWornForm(value) ? "worn" : "speaker";
    } else if (field === "warnedAt" && typeof value === "number") {
        if (value > 0) s.devices[name].warnedAt = Math.round(value);
        else delete s.devices[name].warnedAt;
    }
    return s;
}

/** @param {unknown} raw @returns {string} */
export function normalizeAppKey(raw) {
    const s = String(raw || "").trim().toLowerCase().replace(/[^a-z0-9._ -]/g, "").slice(0, 80);
    return s;
}

/** @param {OutputStore} store @param {string} appKey @param {string} sinkName @returns {OutputStore} */
export function setAppRoute(store, appKey, sinkName) {
    const k = normalizeAppKey(appKey);
    if (!k || !validName(sinkName)) return store;
    const s = copy(store);
    if (!s.appRoutes) s.appRoutes = {};
    s.appRoutes[k] = sinkName;
    return s;
}

/** @param {OutputStore} store @param {string} appKey @returns {OutputStore} */
export function clearAppRoute(store, appKey) {
    const k = normalizeAppKey(appKey);
    if (!k || !store.appRoutes || !store.appRoutes[k]) return store;
    const s = copy(store);
    if (s.appRoutes) delete s.appRoutes[k];
    return s;
}

/** @param {OutputStore} store @param {string} appKey @returns {string} */
export function appRouteFor(store, appKey) {
    const k = normalizeAppKey(appKey);
    return (k && store && store.appRoutes && store.appRoutes[k]) || "";
}

/** @param {OutputStore} store @param {string} name @returns {OutputStore} */
export function forget(store, name) {
    if (!store.devices[name]) return store;
    const s = copy(store);
    delete s.devices[name];
    s.order = s.order.filter(n => n !== name);
    return s;
}

/** @param {OutputStore} store @param {string} name @param {number} vol @returns {OutputStore} */
export function noteVolume(store, name, vol) {
    const r = store.devices[name];
    if (!r || typeof vol !== "number" || !Number.isFinite(vol)) return store;
    const v = round2(vol);
    if (r.volume === v) return store;
    const s = copy(store);
    s.devices[name].volume = v;
    return s;
}

/** @param {OutputStore} store @param {string} name @param {number} now @returns {OutputStore} */
export function gone(store, name, now) {
    if (!store.devices[name]) return store;
    const s = copy(store);
    s.devices[name].seen = now;
    return s;
}

/** @param {OutputStore} store @param {string} name @param {unknown} vol @returns {number | null} */
export function overLimit(store, name, vol) {
    const r = store.devices[name];
    if (!r || !(r.limit > 0) || typeof vol !== "number") return null;
    return vol > r.limit + 0.005 ? r.limit : null;
}

/** @param {string | null | undefined} preset @returns {string} */
export function eqLabel(preset) {
    if (!preset || preset === FLAT) return "";
    return preset.charAt(0).toUpperCase() + preset.slice(1);
}

/** @param {number | undefined} rate @param {string | undefined} fmt @returns {string} */
export function formatLabel(rate, fmt) {
    const parts = [];
    if (typeof rate === "number" && rate >= 8000) {
        const khz = rate / 1000;
        parts.push((Number.isInteger(khz) ? String(khz) : khz.toFixed(1)) + " kHz");
    }
    const f = String(fmt || "").toLowerCase();
    const bits = /^(?:s|u|f)(\d+)/.exec(f);
    if (bits) parts.push(bits[1] + "-bit");
    else if (f === "float32le" || f === "float32be" || f === "float32") parts.push("32-bit");
    return parts.join(" · ");
}

/** @param {{ running?: boolean, effects?: boolean, bypass?: boolean, preset?: string, codec?: string, detail?: string, name?: string, title?: string, sampleRate?: number, sampleFormat?: string } | null | undefined} r */
export function route(r) {
    const o = r || {};
    const running = o.running !== false;
    const eq = running && o.effects && !o.bypass ? eqLabel(o.preset) : "";
    const eqLine = eq ? eq + " EQ" : "EQ off";
    const codec = codecLabel(o.codec);
    const format = formatLabel(o.sampleRate, o.sampleFormat);
    const detail = o.detail ? "With " + o.detail : "";
    return {
        name: o.name || "", title: o.title || "", detail: detail, eq: eq, eqOn: eq !== "", eqLine: eqLine,
        stopped: !running, bypassed: running && !!o.effects && !!o.bypass, codec: codec, format: format,
        line: [eqLine, codec, format].filter(x => x).join(" · ")
    };
}

/** @param {{ name: string, present: boolean, seen: number, codec?: string, detail?: string, sampleRate?: number, sampleFormat?: string }} row @param {string} playing @param {number} now @param {{ eqLine?: string } | null | undefined} [rt] @returns {string} */
export function rowLine(row, playing, now, rt) {
    const here = row.name === playing;
    const parts = [status(row, playing, now)];
    if (here && rt && rt.eqLine) parts.push(rt.eqLine);
    if (row.codec) parts.push(row.codec);
    if (here) {
        const fmt = formatLabel(row.sampleRate, row.sampleFormat);
        if (fmt) parts.push(fmt);
    }
    if (row.detail) parts.push("with " + row.detail);
    return parts.join(" · ");
}

/** @param {{ detail?: string, codec?: string, format?: string } | null | undefined} rt @returns {string} */
export function playingDetail(rt) {
    const o = rt || {};
    return [o.detail || "", o.codec || "", o.format || ""].filter(x => x).join(" · ");
}

/** @param {string[] | null | undefined} presets @param {string | null | undefined} current @param {boolean} [includeStarters] @returns {{ id: string, label: string }[]} */
export function presetChoices(presets, current, includeStarters) {
    const list = (presets || []).filter(p => validPreset(p) && p !== FLAT);
    if (includeStarters) {
        for (const s of STARTER_PRESETS) {
            if (!list.some(p => p.toLowerCase() === s.toLowerCase())) list.push(s);
        }
    }
    if (current && current !== FLAT && list.indexOf(current) < 0 && validPreset(current)) list.push(current);
    return [{ id: "", label: "None" }].concat(list.map(p => ({ id: p, label: eqLabel(p) })));
}

/** @returns {{ id: string, label: string }[]} */
export function policyChoices() {
    return [{ id: "ask", label: "Ask" }, { id: "switch", label: "Always" }, { id: "never", label: "Never" }];
}

/** @param {{ onConnect?: string, kind?: string }} row @returns {string} */
export function policyLine(row) {
    if (row.onConnect === "never") return "Sound stays where it is; choose it in Sound";
    const line = row.onConnect === "switch" ? "Plays through it as soon as it's here" : "Asks before playing through it";
    return row.kind === "bluetooth" ? line + ". If another Bluetooth device is playing, their order decides" : line;
}

/** @returns {{ id: string, label: string }[]} */
export function limitChoices() {
    return LIMITS.map(v => ({ id: String(v), label: v ? Math.round(v * 100) + " %" : "None" }));
}

/** @param {{ name: string, present: boolean, seen: number }} row @param {string} playing @param {number} now @returns {string} */
export function status(row, playing, now) {
    if (row.present && row.name === playing) return "Playing";
    if (row.present) return "Connected";
    if (!row.seen) return "Not connected";
    return "Not connected · " + ago(now - row.seen);
}

/** @param {number} ms @returns {string} */
export function ago(ms) {
    const m = Math.max(0, Math.round(ms / 60000));
    if (m < 2) return "just now";
    if (m < 60) return m + " min ago";
    const h = Math.round(m / 60);
    if (h < 24) return h + " h ago";
    const d = Math.round(h / 24);
    return d === 1 ? "yesterday" : d + " days ago";
}

/** @param {OutputDevice} dev */
export function askCard(dev) {
    return {
        key: "output:" + dev.name, kind: "output", id: dev.name, name: dev.name,
        title: "Play on " + short(dev.title) + "?",
        sub: "",
        glyph: dev.glyph || "", image: dev.image || "", link: dev.kind === "bluetooth" ? "bluetooth" : dev.kind === "usb" ? "usb" : ""
    };
}

/** @param {{ glyph?: string, title?: string }} to */
export function fallbackNote(to) {
    return { kind: "output", glyph: to.glyph || "", label: "Sound on " + short(to.title), value: "", ring: -1 };
}

/** @param {{ glyph?: string, title?: string }} dev @param {"paused" | "resumed"} state */
export function handoffNote(dev, state) {
    const label = state === "paused" ? "Paused for " + short(dev.title) : "Resumed on " + short(dev.title);
    return { kind: "output", glyph: dev.glyph || "", label: label, value: state === "paused" ? "Voice / other device" : "", ring: -1 };
}

export const ASKS = ["bluetooth", "usb"];
export const CHURN_MS = 2000;
export const REAPPEAR_MS = 5000;
export const USB_RESET_MS = 8000;

/** @param {{name:string,to:string,at:number}|null} lost @param {OutputDevice} d @param {string} current @param {number} now */
export function returningUsb(lost, d, current, now) {
    return !!lost && d.kind === "usb" && d.name === lost.name && current === lost.to
        && now >= lost.at && now - lost.at < USB_RESET_MS;
}

/** @param {string} name */
export function usbBase(name) {
    return String(name || "").replace(/\.(?:analog|iec958|pro-output|hdmi|digital)[-.].*$/, "");
}

/** @param {OutputRow[]} rows */
export function missingPreferred(rows) {
    const first = rows.find(r => r.onConnect !== "never");
    if (!first || first.present || first.kind !== "usb") return null;
    return rows.some(r => r.present && usbBase(r.name) === usbBase(first.name)) ? null : first;
}

/** @param {OutputDevice | null | undefined} d */
export function btTransport(d) {
    if (d?.kind !== "bluetooth" || !d.address) return "";
    const profile = d.profile || "";
    if (/^(?:headset-head-unit|handsfree-head-unit|h[fs]p[-_](?:hf|hs|ag))(?:$|[-_])/i.test(profile)) return "voice";
    if (/^a2dp[-_]sink(?:$|[-_])/i.test(profile)) return "music";
    if (profile) return "";
    if (/^(?:msbc|cvsd|lc3)$/i.test(d.codec || "")) return "voice";
    return /^(?:aac|sbc|sbc_xq|ldac|aptx(?:[-_]?(?:hd|ll|adaptive))?)$/i.test(d.codec || "") ? "music" : "";
}

/** @param {OutputDevice | null | undefined} d */
export function sonyTransport(d) {
    if (!/^(?:Sony\b|WF-C510\b)/i.test(d?.title || "")) return "";
    return btTransport(d);
}

/** @param {{identity?: string, dbusName?: string, uniqueId?: number, trackTitle?: string, trackArtist?: string}} p */
export function musicTrack(p) {
    const app = p.identity || (p.dbusName || "").replace(/^org\.mpris\.MediaPlayer2\./, "");
    if (!/^(?:cider|spotify|youtube music)$/i.test(app) || !p.trackTitle?.trim() || !p.trackArtist?.trim()) return "";
    return JSON.stringify([p.uniqueId, p.trackTitle, p.trackArtist]);
}

/** @param {{ name?: string, address?: string, title?: string, kind?: string } | null | undefined} a @param {{ name?: string, address?: string, title?: string, kind?: string } | null | undefined} b @returns {boolean} */
export function sameDevice(a, b) {
    if (!a || !b) return false;
    if (a.name && a.name === b.name) return true;
    if (a.address && a.address === b.address) return true;
    return !!a.title && a.title === b.title && a.kind === b.kind;
}

/** @param {(GoneDevice | null | undefined)[] | null | undefined} gone @param {number} now @returns {GoneDevice[]} */
export function recentGone(gone, now) {
    return (gone || []).filter(/** @type {(g: GoneDevice | null | undefined) => g is GoneDevice} */ (g => !!g && now - g.at >= 0 && now - g.at < REAPPEAR_MS));
}

/** @param {OutputDevice | null | undefined} dev @param {(GoneDevice | null | undefined)[] | null | undefined} gone @param {number} now @returns {boolean} */
export function freshConnect(dev, gone, now) {
    if (!dev || !dev.kind || ASKS.indexOf(dev.kind) < 0) return false;
    for (const g of recentGone(gone, now)) {
        if (now - g.at < CHURN_MS) return false;
        if (sameDevice(g, dev)) return false;
    }
    return true;
}

/**
 * @param {readonly { name: string, title?: string, kind?: string, bus?: string, internal?: boolean, jack?: boolean }[]} sources
 * @returns {{ name: string, title: string } | null}
 */
export function pickGoodMic(sources) {
    const list = (sources || []).filter(s => s && s.name && !isEffects(s.name) && s.name !== "kuwai_dictation_mic"
        && s.kind !== "bluetooth" && !/^bluez_input\./.test(s.name));
    if (!list.length) return null;
    const score = (/** @type {{ bus?: string, jack?: boolean, internal?: boolean }} */ s) =>
        s.bus === "usb" ? 0 : s.jack ? 1 : s.internal ? 2 : 3;
    const best = list.slice().sort((a, b) => score(a) - score(b))[0];
    return { name: best.name, title: best.title || cleanMicName(best.name, { internal: best.internal, jack: best.jack }) };
}

/**
 * @param {{
 *   activeOutput?: OutputDevice | null,
 *   activeSource?: { name?: string, title?: string, kind?: string } | null,
 *   sources?: readonly { name: string, title?: string, kind?: string, bus?: string, internal?: boolean, jack?: boolean }[],
 *   micInUse?: boolean
 * }} ctx
 * @returns {{ kind: "degraded" | "protected", title: string, detail: string, goodMic: { name: string, title: string } | null } | null}
 */
export function callAudioState(ctx) {
    const out = ctx && ctx.activeOutput;
    if (!out || out.kind !== "bluetooth") return null;
    const mode = btTransport(out);
    const outLabel = short(out.title || "Headphones");
    if (mode === "voice") {
        const goodMic = pickGoodMic(ctx.sources || []);
        return {
            kind: "degraded",
            title: "Call mode on " + outLabel,
            detail: goodMic
                ? "Using headset mic lowers audio quality. Switch mic to " + goodMic.title + " to restore stereo."
                : "Audio is in lower-quality hands-free mode.",
            goodMic: goodMic
        };
    }
    if (mode === "music" && ctx.micInUse && ctx.activeSource && ctx.activeSource.name
            && !/^bluez_input\./.test(ctx.activeSource.name) && ctx.activeSource.kind !== "bluetooth") {
        const micLabel = ctx.activeSource.title || cleanMicName(ctx.activeSource.name);
        return {
            kind: "protected",
            title: "Stereo kept on " + outLabel,
            detail: "Call mic is " + micLabel + " so headphone quality stays high.",
            goodMic: null
        };
    }
    return null;
}

/**
 * @param {{
 *   pwReady?: boolean,
 *   activeOutput?: OutputDevice | null,
 *   sinkCount?: number,
 *   muted?: boolean,
 *   volume?: number,
 *   hasPlayingApp?: boolean,
 *   callState?: { kind: "degraded" | "protected", title: string, detail: string, goodMic: { name: string, title: string } | null } | null,
 *   btConnecting?: { name: string, address: string } | null,
 *   btFailed?: { name: string, address: string, reason: string } | null,
 *   usbProfileOff?: { title: string, card: string } | null,
 *   eqStopped?: boolean,
 *   hasEqUnit?: boolean
 * }} ctx
 * @returns {{ id: string, tone: "critical" | "warning" | "info" | "positive", icon: string, title: string, detail: string, actionLabel: string, target?: string } | null}
 */
export function soundIssue(ctx) {
    const c = ctx || {};
    if (c.pwReady === false) {
        return {
            id: "service-down", tone: "critical", icon: "warning",
            title: "Sound service isn’t responding",
            detail: "Audio outputs can’t be reached right now.",
            actionLabel: "Restart audio"
        };
    }
    if (c.btFailed && c.btFailed.name) {
        return {
            id: "bt-failed", tone: "warning", icon: "bluetooth-x",
            title: "Couldn’t connect to " + short(c.btFailed.name),
            detail: c.btFailed.reason || "Check power and range, then try again.",
            actionLabel: "Try again",
            target: c.btFailed.address
        };
    }
    if (c.btConnecting && c.btConnecting.name) {
        return {
            id: "bt-connecting", tone: "info", icon: "bluetooth",
            title: "Connecting to " + short(c.btConnecting.name) + "…",
            detail: "Waiting for the audio link to come up.",
            actionLabel: ""
        };
    }
    if (c.usbProfileOff && c.usbProfileOff.card) {
        return {
            id: "profile-off", tone: "warning", icon: "plug",
            title: c.usbProfileOff.title + " audio profile is off",
            detail: "The device is connected, but playback is disabled on its card.",
            actionLabel: "Enable audio",
            target: c.usbProfileOff.card
        };
    }
    if (!c.activeOutput && (c.sinkCount || 0) === 0) {
        return {
            id: "no-output", tone: "warning", icon: "speaker-simple-x",
            title: "No sound outputs available",
            detail: "Connect headphones, speakers or a DAC, or check USB connections.",
            actionLabel: "Check connections"
        };
    }
    if (c.callState && c.callState.kind === "degraded") {
        return {
            id: "wrong-profile", tone: "warning", icon: "headphones",
            title: c.callState.title,
            detail: c.callState.detail,
            actionLabel: "Restore stereo",
            target: c.callState.goodMic ? c.callState.goodMic.name : ""
        };
    }
    if (c.activeOutput && c.muted) {
        return {
            id: "muted", tone: "warning", icon: "speaker-simple-x",
            title: "Sound is muted",
            detail: short(c.activeOutput.title || "Current output") + " won’t play until unmuted.",
            actionLabel: "Unmute"
        };
    }
    if (c.activeOutput && typeof c.volume === "number" && c.volume <= 0.005 && c.hasPlayingApp) {
        return {
            id: "zero-volume", tone: "warning", icon: "speaker-none",
            title: "Volume is at 0%",
            detail: "Audio is playing, but the output level is turned all the way down.",
            actionLabel: "Set to 30%"
        };
    }
    if (c.callState && c.callState.kind === "protected") {
        return {
            id: "call-protected", tone: "positive", icon: "microphone",
            title: c.callState.title,
            detail: c.callState.detail,
            actionLabel: ""
        };
    }
    if (c.eqStopped) {
        return {
            id: "eq-stopped", tone: "info", icon: "equalizer",
            title: "EQ isn’t running",
            detail: c.hasEqUnit ? "Your sound profiles come back when EQ starts." : "Start EasyEffects to use your sound profiles.",
            actionLabel: c.hasEqUnit ? "Start EQ" : ""
        };
    }
    return null;
}

/** @param {string | undefined} mode @returns {{ id: "smooth" | "hires" | "follow", label: string, detail: string }} */
export function rateModeInfo(mode) {
    if (mode === "hires") return { id: "hires", label: "96 kHz smooth", detail: "Fixed at 96 kHz — no clicks between apps and high-res music" };
    if (mode === "follow") return { id: "follow", label: "Follow source", detail: "Switches rate per track (44.1–192 kHz) — may pause briefly on rate changes" };
    return { id: "smooth", label: "48 kHz smooth", detail: "Fixed at 48 kHz — no clicks or dropouts between apps and music" };
}

/** @returns {{ id: "smooth" | "hires" | "follow", label: string }[]} */
export function rateModeChoices() {
    return [
        { id: "smooth", label: "48 kHz" },
        { id: "hires", label: "96 kHz" },
        { id: "follow", label: "Follow source" }
    ];
}

export const RESUME_BEFORE_MS = 1000;
export const RESUME_AFTER_MS = 3000;

/** @param {(PlayerState | null | undefined)[] | null | undefined} players @param {number} at @param {string} toKind @returns {{ at: number, names: string[] } | null} */
export function resumeArm(players, at, toKind) {
    if (ASKS.indexOf(toKind) < 0) return null;
    const names = (players || [])
        .filter(/** @type {(p: PlayerState | null | undefined) => p is PlayerState & { name: string }} */ (p => !!p && !!p.name && (!!p.playing || (typeof p.stoppedAt === "number" && at - p.stoppedAt >= 0 && at - p.stoppedAt <= RESUME_BEFORE_MS))))
        .map(p => p.name);
    return names.length ? { at: at, names: names } : null;
}

/** @param {{ at: number, names: string[] } | null | undefined} arm @param {(PlayerState | null | undefined)[] | null | undefined} players @param {number} now @returns {string[]} */
export function toResume(arm, players, now) {
    if (!arm || now - arm.at > RESUME_AFTER_MS || now < arm.at) return [];
    return (players || [])
        .filter(/** @type {(p: PlayerState | null | undefined) => p is PlayerState & { name: string }} */ (p => !!p && !!p.name && arm.names.indexOf(p.name) >= 0 && !!p.paused && typeof p.stoppedAt === "number"
                                       && p.stoppedAt >= arm.at - RESUME_BEFORE_MS && p.stoppedAt <= arm.at + RESUME_AFTER_MS))
        .map(p => p.name);
}
