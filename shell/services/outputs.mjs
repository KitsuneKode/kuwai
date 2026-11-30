export const VERSION = 1;
export const FLAT = "No effects";
export const POLICIES = ["ask", "switch", "never"];
export const LIMITS = [0, 0.5, 0.7, 0.85];
export const SAFE_DEFAULT = 0.3;
export const FRESH_MS = 6000;
export const INTENT_MS = 5000;
export const RANKS = { usb: 0, bluetooth: 1, other: 2, builtin: 3, hdmi: 4 };
export const MAKERS = ["Kiwi Ears", "Audio-Technica", "Sennheiser", "Soundcore", "Moondrop", "Truthear", "JadeAudio", "Samsung", "OnePlus",
                       "Xiaomi", "Nothing", "Google", "Realme", "Anker", "Jabra", "Apple", "Beats", "Sony", "Bose", "FiiO", "JBL", "7Hz", "BOYA"];
const CODECS = { sbc: "SBC", sbc_xq: "SBC XQ", aac: "AAC", aac_eld: "AAC-ELD", aptx: "aptX", aptx_hd: "aptX HD", aptx_ll: "aptX LL",
                 ldac: "LDAC", lc3: "LC3", lc3plus_h3: "LC3plus", opus_05: "Opus", opus_g: "Opus", faststream: "FastStream", msbc: "mSBC", cvsd: "CVSD" };

export function empty() {
    return { version: VERSION, order: [], devices: {} };
}

export function short(t) {
    t = String(t || "");
    for (const m of MAKERS) if (t.toLowerCase().startsWith(m.toLowerCase() + " ") && t.length > m.length + 1) return t.slice(m.length + 1);
    return t;
}

export function isEffects(name) {
    return /^(easyeffects_|ee_)/.test(String(name || ""));
}

export function kindOf(props, name) {
    const p = props || {};
    const n = String(name || p["node.name"] || "");
    if (p["device.api"] === "bluez5" || p["api.bluez5.address"] || /^bluez_output\./.test(n)) return "bluetooth";
    if (/hdmi|displayport|iec958/i.test(String(p["device.profile.name"] || "")) || /\.hdmi-/.test(n)) return "hdmi";
    if (p["device.bus"] === "usb" || /^alsa_output\.usb-/.test(n)) return "usb";
    if (p["device.bus"] === "pci" || p["device.form-factor"] === "internal" || /^alsa_output\.pci-/.test(n)) return "builtin";
    return "other";
}

export function rank(kind) {
    return Object.prototype.hasOwnProperty.call(RANKS, kind) ? RANKS[kind] : RANKS.other;
}

export function codecLabel(codec) {
    const c = String(codec || "").toLowerCase();
    if (!c) return "";
    return CODECS[c] || c.toUpperCase();
}

export function defaults(kind) {
    return { onConnect: kind === "hdmi" ? "never" : "ask", eq: "", limit: 0, volume: null };
}

function clamp01(v) {
    return Math.max(0, Math.min(1, Number(v) || 0));
}

function round2(v) {
    return Math.round(clamp01(v) * 100) / 100;
}

function cleanRecord(name, r) {
    if (!r || typeof r !== "object") return null;
    const kind = Object.prototype.hasOwnProperty.call(RANKS, r.kind) ? r.kind : "other";
    const d = defaults(kind);
    const out = {
        title: typeof r.title === "string" ? r.title.slice(0, 120) : name,
        kind: kind,
        onConnect: POLICIES.indexOf(r.onConnect) >= 0 ? r.onConnect : d.onConnect,
        eq: typeof r.eq === "string" && validPreset(r.eq) ? r.eq : d.eq,
        limit: typeof r.limit === "number" && r.limit > 0 && r.limit <= 1 ? round2(r.limit) : 0,
        volume: typeof r.volume === "number" && Number.isFinite(r.volume) ? round2(r.volume) : null,
        seen: typeof r.seen === "number" && Number.isFinite(r.seen) ? r.seen : 0
    };
    if (typeof r.started === "number" && Number.isFinite(r.started)) out.started = round2(r.started);
    if (typeof r.detail === "string" && r.detail) out.detail = r.detail.slice(0, 120);
    return out;
}

export function validName(name) {
    return typeof name === "string" && name.length > 0 && name.length <= 256 && !/[\/\0\n]/.test(name) && !isEffects(name);
}

export function validPreset(p) {
    return typeof p === "string" && p.length <= 128 && !/[\/\0\n\\]/.test(p) && !/^\./.test(p);
}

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

export function serialize(store) {
    return JSON.stringify({ version: VERSION, order: store.order, devices: store.devices }, null, 2) + "\n";
}

function copy(store) {
    const devices = {};
    for (const k of Object.keys(store.devices || {})) devices[k] = Object.assign({}, store.devices[k]);
    return { version: VERSION, order: (store.order || []).slice(), devices: devices };
}

function insertByRank(store, order, name, kind) {
    const r = rank(kind);
    const at = order.findIndex(n => rank((store.devices[n] || {}).kind) > r);
    const out = order.filter(n => n !== name);
    if (at < 0) out.push(name);
    else out.splice(Math.min(at, out.length), 0, name);
    return out;
}

export function policy(store, name, kind) {
    const r = store.devices[name];
    return r ? r.onConnect : defaults(kind || "other").onConnect;
}

export function adopt(store, dev, now, eqFound) {
    const s = copy(store);
    if (!validName(dev.name)) return s;
    const was = s.devices[dev.name];
    const d = defaults(dev.kind);
    const rec = was ? Object.assign({}, was) : {
        title: dev.title || dev.name, kind: dev.kind, onConnect: d.onConnect,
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

export function appear(store, dev, now, safe, eqFound) {
    const known = !!store.devices[dev.name];
    const s = adopt(store, dev, now, eqFound);
    const rec = s.devices[dev.name];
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

export function anchor(ctx) {
    const c = ctx || {};
    if (!c.armed || !c.inUse || isEffects(c.inUse)) return "";
    if (c.liveDefault !== c.inUse || c.configured === c.inUse) return "";
    if ((c.present || []).indexOf(c.inUse) < 0) return "";
    return c.inUse;
}

export function needsFlat(report, name, isNew) {
    const st = ((report || {}).sinks || {})[name];
    return !!isNew && !!(report && report.readable) && !!st && st.eq === null && st.legacy === null;
}

export function fallback(store, gone, present) {
    const here = (present || []).filter(p => p && p.name !== gone && !isEffects(p.name));
    if (!here.length) return null;
    const rows = ordered(store, here).filter(r => r.present);
    const allowed = rows.filter(r => r.onConnect !== "never");
    const pick = (allowed.length ? allowed : rows)[0];
    return pick ? pick.name : null;
}

export function autoloadEq(report, name) {
    const st = ((report || {}).sinks || {})[name];
    if (!st || typeof st.eq !== "string") return null;
    return st.eq === FLAT ? "" : st.eq;
}

export function ordered(store, present, report) {
    const live = {};
    for (const p of present || []) if (p && validName(p.name)) live[p.name] = p;
    let order = (store.order || []).filter(n => store.devices[n]);
    const temp = { devices: Object.assign({}, store.devices) };
    for (const n of Object.keys(live)) if (!temp.devices[n]) temp.devices[n] = { kind: live[n].kind || "other" };
    for (const n of Object.keys(live)) if (order.indexOf(n) < 0) order = insertByRank(temp, order, n, temp.devices[n].kind);
    return order.map((n, i) => {
        const r = store.devices[n] || null;
        const p = live[n] || null;
        const kind = (p && p.kind) || (r && r.kind) || "other";
        const d = defaults(kind);
        return {
            name: n, index: i, present: !!p, known: !!r, kind: kind,
            title: (p && p.title) || (r && r.title) || n,
            detail: (p && p.detail) || (r && r.detail) || "",
            onConnect: r ? r.onConnect : d.onConnect,
            eq: p && autoloadEq(report, n) !== null ? autoloadEq(report, n) : r ? r.eq : d.eq,
            limit: r ? r.limit : 0,
            volume: p && typeof p.volume === "number" ? round2(p.volume) : r ? r.volume : null,
            started: r && typeof r.started === "number" ? r.started : null,
            seen: r ? r.seen : 0,
            codec: p ? codecLabel(p.codec) : ""
        };
    });
}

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

export function setField(store, dev, field, value) {
    const name = dev && dev.name;
    if (!validName(name)) return store;
    if (field === "onConnect" && POLICIES.indexOf(value) < 0) return store;
    if (field === "eq" && !validPreset(value)) return store;
    if (field === "limit" && !(typeof value === "number" && value >= 0 && value <= 1)) return store;
    if (["onConnect", "eq", "limit"].indexOf(field) < 0) return store;
    const s = store.devices[name] ? copy(store) : adopt(store, { name: name, kind: dev.kind || "other", title: dev.title || name }, dev.seen || 0);
    s.devices[name][field] = field === "limit" ? round2(value) : value;
    return s;
}

export function forget(store, name) {
    if (!store.devices[name]) return store;
    const s = copy(store);
    delete s.devices[name];
    s.order = s.order.filter(n => n !== name);
    return s;
}

export function noteVolume(store, name, vol) {
    const r = store.devices[name];
    if (!r || typeof vol !== "number" || !Number.isFinite(vol)) return store;
    const v = round2(vol);
    if (r.volume === v) return store;
    const s = copy(store);
    s.devices[name].volume = v;
    return s;
}

export function gone(store, name, now) {
    if (!store.devices[name]) return store;
    const s = copy(store);
    s.devices[name].seen = now;
    return s;
}

export function overLimit(store, name, vol) {
    const r = store.devices[name];
    if (!r || !(r.limit > 0) || typeof vol !== "number") return null;
    return vol > r.limit + 0.005 ? r.limit : null;
}

export function eqLabel(preset) {
    if (!preset || preset === FLAT) return "";
    return preset.charAt(0).toUpperCase() + preset.slice(1);
}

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

export function rowLine(row, playing, now, rt) {
    const here = row.name === playing;
    const parts = [status(row, playing, now)];
    if (here && rt && rt.eqLine) parts.push(rt.eqLine);
    if (row.codec) parts.push(row.codec);
    if (row.detail) parts.push("with " + row.detail);
    return parts.join(" · ");
}

export function playingDetail(rt) {
    const o = rt || {};
    return [o.detail || "", o.codec || ""].filter(x => x).join(" · ");
}

export function presetChoices(presets, current) {
    const list = (presets || []).filter(p => validPreset(p) && p !== FLAT);
    if (current && current !== FLAT && list.indexOf(current) < 0 && validPreset(current)) list.push(current);
    return [{ id: "", label: "None" }].concat(list.map(p => ({ id: p, label: eqLabel(p) })));
}

export function policyChoices() {
    return [{ id: "ask", label: "Ask" }, { id: "switch", label: "Always" }, { id: "never", label: "Never" }];
}

export function limitChoices() {
    return LIMITS.map(v => ({ id: String(v), label: v ? Math.round(v * 100) + " %" : "None" }));
}

export function status(row, playing, now) {
    if (row.name === playing) return "Playing";
    if (row.present) return "Connected";
    if (!row.seen) return "Not connected";
    return "Not connected · " + ago(now - row.seen);
}

export function ago(ms) {
    const m = Math.max(0, Math.round(ms / 60000));
    if (m < 2) return "just now";
    if (m < 60) return m + " min ago";
    const h = Math.round(m / 60);
    if (h < 24) return h + " h ago";
    const d = Math.round(h / 24);
    return d === 1 ? "yesterday" : d + " days ago";
}

export function askCard(dev) {
    return {
        key: "output:" + dev.name, kind: "output", id: dev.name, name: dev.name,
        title: "Play on " + short(dev.title) + "?",
        sub: "",
        glyph: dev.glyph || "", image: dev.image || "", link: dev.kind === "bluetooth" ? "bluetooth" : dev.kind === "usb" ? "usb" : ""
    };
}

export function fallbackNote(to) {
    return { kind: "output", glyph: to.glyph || "", label: "Sound on " + short(to.title), value: "", ring: -1 };
}

export const ASKS = ["bluetooth", "usb"];
export const CHURN_MS = 2000;
export const REAPPEAR_MS = 5000;

export function sameDevice(a, b) {
    if (!a || !b) return false;
    if (a.name && a.name === b.name) return true;
    if (a.address && a.address === b.address) return true;
    return !!a.title && a.title === b.title && a.kind === b.kind;
}

export function recentGone(gone, now) {
    return (gone || []).filter(g => g && now - g.at >= 0 && now - g.at < REAPPEAR_MS);
}

export function freshConnect(dev, gone, now) {
    if (!dev || ASKS.indexOf(dev.kind) < 0) return false;
    for (const g of recentGone(gone, now)) {
        if (now - g.at < CHURN_MS) return false;
        if (sameDevice(g, dev)) return false;
    }
    return true;
}

export const RESUME_BEFORE_MS = 1000;
export const RESUME_AFTER_MS = 3000;

export function resumeArm(players, at, toKind) {
    if (ASKS.indexOf(toKind) < 0) return null;
    const names = (players || []).filter(p => p && p.name && (p.playing || (typeof p.stoppedAt === "number" && at - p.stoppedAt >= 0 && at - p.stoppedAt <= RESUME_BEFORE_MS)))
                                 .map(p => p.name);
    return names.length ? { at: at, names: names } : null;
}

export function toResume(arm, players, now) {
    if (!arm || now - arm.at > RESUME_AFTER_MS || now < arm.at) return [];
    return (players || []).filter(p => p && arm.names.indexOf(p.name) >= 0 && p.paused && typeof p.stoppedAt === "number"
                                       && p.stoppedAt >= arm.at - RESUME_BEFORE_MS && p.stoppedAt <= arm.at + RESUME_AFTER_MS)
                          .map(p => p.name);
}
