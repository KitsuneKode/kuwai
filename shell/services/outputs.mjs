// @ts-check

/**
 * @typedef {"ask" | "switch" | "never"} OutputPolicy
 * @typedef {{ onConnect: OutputPolicy, eq: string, limit: number, volume: number | null }} OutputDefaults
 * @typedef {{
 *   title: string, kind: string, onConnect: string, eq: string,
 *   limit: number, volume: number | null, seen: number,
 *   started?: number, detail?: string, worn?: string
 * }} OutputRecord
 * @typedef {{ version: number, order: string[], devices: Record<string, OutputRecord> }} OutputStore
 * @typedef {{
 *   name: string, kind?: string, title?: string, detail?: string,
 *   volume?: number, codec?: string, seen?: number, glyph?: string,
 *   image?: string, address?: string, profile?: string
 * }} OutputDevice
 * @typedef {{ readable?: boolean, sinks?: Record<string, { eq?: string | null, legacy?: string | null }> } | null | undefined} EqReport
 * @typedef {{
 *   name: string, index: number, present: boolean, known: boolean, kind: string,
 *   title: string, detail: string, onConnect: string, eq: string, limit: number,
 *   volume: number | null, started: number | null, seen: number, codec: string
 * }} OutputRow
 * @typedef {{
 *   prev?: string, next?: string, behind?: string, intent?: string, intentAt?: number,
 *   now: number, freshAt?: Record<string, number>, store: OutputStore, kind?: string,
 *   present?: string[]
 * }} GuardCtx
 * @typedef {{ name?: string, address?: string, title?: string, kind?: string, at: number }} GoneDevice
 * @typedef {{ name?: string, playing?: boolean, paused?: boolean, stoppedAt?: number }} PlayerState
 */

export const VERSION = 1;
export const FLAT = "No effects";
export const POLICIES = ["ask", "switch", "never"];
export const LIMITS = [0, 0.5, 0.7, 0.85];
export const SAFE_DEFAULT = 0.3;
export const FRESH_MS = 6000;
export const INTENT_MS = 5000;
/** @type {Record<string, number>} */
export const RANKS = { usb: 0, bluetooth: 1, other: 2, builtin: 3, hdmi: 4 };
export const MAKERS = ["Kiwi Ears", "Audio-Technica", "Sennheiser", "Soundcore", "Moondrop", "Truthear", "JadeAudio", "Samsung", "OnePlus",
                       "Xiaomi", "Nothing", "Google", "Realme", "Anker", "Jabra", "Apple", "Beats", "Sony", "Bose", "FiiO", "JBL", "7Hz", "BOYA"];
/** @type {Record<string, string>} */
const CODECS = { sbc: "SBC", sbc_xq: "SBC XQ", aac: "AAC", aac_eld: "AAC-ELD", aptx: "aptX", aptx_hd: "aptX HD", aptx_ll: "aptX LL",
                 ldac: "LDAC", lc3: "LC3", lc3plus_h3: "LC3plus", opus_05: "Opus", opus_g: "Opus", faststream: "FastStream", msbc: "mSBC", cvsd: "CVSD" };

/** @returns {OutputStore} */
export function empty() {
    return { version: VERSION, order: [], devices: {} };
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

/** @type {[string, RegExp][]} */
const SOUND_NAMES = [
    ["speaker", /\bspeakers?\b|sound ?bar|\bboost\b|\bflip ?\d|\bcharge ?\d|\bclip ?\d|\bgo ?\d\b|partybox|soundlink|\bsrs-|boom|homepod|\bsonos|\becho\b|\bnest\b|subwoofer|\btv\b|receiver/i],
    ["earbuds", /buds|\bpods\b|airpods(?! max)|\bwf-|\btws\b|liberty|\biems?\b|earphone|in-ear|\bear ?\(|neckband|airdopes/i],
    ["headphones", /headphone|headset|airpods max|\bwh-|quietcomfort|\bqc ?\d|\blife q|\bspace (one|q)|momentum|fiio|audiocular|qudelix|\bdac\b/i]
];
export const WORN = ["iem", "earbuds", "headphones"];

/** @param {unknown} text @returns {string} */
export function soundKind(text) {
    const s = String(text || "");
    for (const [kind, re] of SOUND_NAMES) if (re.test(s)) return kind;
    return "";
}

/**
 * @param {{ kind?: string, names?: unknown[], art?: string, jack?: boolean, said?: string }} d
 * @returns {boolean}
 */
export function wornOnEars({ kind = "", names = [], art = "", jack = false, said = "" }) {
    if (said) return said === "worn";
    if (kind === "hdmi") return false;
    if (kind === "builtin") return jack;
    if (art) return WORN.indexOf(art) >= 0;
    return WORN.indexOf(soundKind(names.filter(n => n).join(" "))) >= 0;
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
    return out;
}

/** @param {OutputStore} store @returns {string} */
export function serialize(store) {
    return JSON.stringify({ version: VERSION, order: store.order, devices: store.devices }, null, 2) + "\n";
}

/** @param {OutputStore} store @returns {OutputStore} */
function copy(store) {
    /** @type {Record<string, OutputRecord>} */
    const devices = {};
    for (const k of Object.keys(store.devices || {})) devices[k] = Object.assign({}, store.devices[k]);
    return { version: VERSION, order: (store.order || []).slice(), devices: devices };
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
    if (policy(ctx.store, next, ctx.kind) === "switch") return "accept";
    if (!prev || (ctx.present || []).indexOf(prev) < 0) return "accept";
    return "revert";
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
        return {
            name: n, index: i, present: !!p, known: !!r, kind: kind,
            title: (p && p.title) || (r && r.title) || n,
            detail: (p && p.detail) || (r && r.detail) || "",
            onConnect: r ? r.onConnect : d.onConnect,
            eq: eqAuto !== null ? eqAuto : r ? r.eq : d.eq,
            limit: r ? r.limit : 0,
            volume: p && typeof p.volume === "number" ? round2(p.volume) : r ? r.volume : null,
            started: r && typeof r.started === "number" ? r.started : null,
            seen: r ? r.seen : 0,
            codec: p ? codecLabel(p.codec) : ""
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

/** @param {OutputStore} store @param {OutputDevice | null | undefined} dev @param {string} field @param {unknown} value @returns {OutputStore} */
export function setField(store, dev, field, value) {
    const name = dev && dev.name;
    if (!validName(name)) return store;
    if (field === "onConnect" && (typeof value !== "string" || POLICIES.indexOf(value) < 0)) return store;
    if (field === "eq" && !validPreset(value)) return store;
    if (field === "limit" && !(typeof value === "number" && value >= 0 && value <= 1)) return store;
    if (field === "worn" && value !== "worn" && value !== "speaker") return store;
    if (["onConnect", "eq", "limit", "worn"].indexOf(field) < 0) return store;
    const s = store.devices[name] ? copy(store) : adopt(store, { name: name, kind: (dev && dev.kind) || "other", title: (dev && dev.title) || name }, (dev && dev.seen) || 0);
    if (field === "onConnect" && typeof value === "string") s.devices[name].onConnect = value;
    else if (field === "eq" && typeof value === "string") s.devices[name].eq = value;
    else if (field === "limit" && typeof value === "number") s.devices[name].limit = round2(value);
    else if (field === "worn" && typeof value === "string") s.devices[name].worn = value;
    return s;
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

/** @param {{ running?: boolean, effects?: boolean, bypass?: boolean, preset?: string, codec?: string, detail?: string, name?: string, title?: string } | null | undefined} r */
export function route(r) {
    const o = r || {};
    const running = o.running !== false;
    const eq = running && o.effects && !o.bypass ? eqLabel(o.preset) : "";
    const eqLine = eq ? eq + " EQ" : "EQ off";
    const codec = codecLabel(o.codec);
    const detail = o.detail ? "With " + o.detail : "";
    return {
        name: o.name || "", title: o.title || "", detail: detail, eq: eq, eqOn: eq !== "", eqLine: eqLine,
        stopped: !running, bypassed: running && !!o.effects && !!o.bypass, codec: codec,
        line: [eqLine, codec].filter(x => x).join(" · ")
    };
}

/** @param {{ name: string, present: boolean, seen: number, codec?: string, detail?: string }} row @param {string} playing @param {number} now @param {{ eqLine?: string } | null | undefined} [rt] @returns {string} */
export function rowLine(row, playing, now, rt) {
    const here = row.name === playing;
    const parts = [status(row, playing, now)];
    if (here && rt && rt.eqLine) parts.push(rt.eqLine);
    if (row.codec) parts.push(row.codec);
    if (row.detail) parts.push("with " + row.detail);
    return parts.join(" · ");
}

/** @param {{ detail?: string, codec?: string } | null | undefined} rt @returns {string} */
export function playingDetail(rt) {
    const o = rt || {};
    return [o.detail || "", o.codec || ""].filter(x => x).join(" · ");
}

/** @param {string[] | null | undefined} presets @param {string | null | undefined} current @returns {{ id: string, label: string }[]} */
export function presetChoices(presets, current) {
    const list = (presets || []).filter(p => validPreset(p) && p !== FLAT);
    if (current && current !== FLAT && list.indexOf(current) < 0 && validPreset(current)) list.push(current);
    return [{ id: "", label: "None" }].concat(list.map(p => ({ id: p, label: eqLabel(p) })));
}

/** @returns {{ id: string, label: string }[]} */
export function policyChoices() {
    return [{ id: "ask", label: "Ask" }, { id: "switch", label: "Always" }, { id: "never", label: "Never" }];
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
