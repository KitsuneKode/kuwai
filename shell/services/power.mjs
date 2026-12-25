// @ts-check
export const PROFILES = ["power-saver", "balanced", "performance"];

/** @type {Record<string, string>} */
export const LABELS = { "power-saver": "Power Saver", balanced: "Balanced", performance: "Performance" };

export const SITUATIONS = ["docked", "balanced", "battery"];

/** @type {Record<string, string>} */
export const SITUATION_LABELS = { docked: "Docked", balanced: "Balanced", battery: "Battery" };

/** @type {Record<string, string>} */
export const SITUATION_KEYS = { docked: "powerDocked", balanced: "powerBalanced", battery: "powerBattery" };

/** @type {Record<string, { profile: string, label: string }>} */
const FIRMWARE = {
    "low-power": { profile: "power-saver", label: "Quiet" },
    quiet: { profile: "power-saver", label: "Quiet" },
    cool: { profile: "power-saver", label: "Cool" },
    balanced: { profile: "balanced", label: "Balanced" },
    "balanced-performance": { profile: "balanced", label: "Balanced" },
    performance: { profile: "performance", label: "Performance" },
    "max-power": { profile: "", label: "Extreme" },
    custom: { profile: "", label: "Custom" },
};

const INTERNAL = /^(eDP|LVDS|DSI)-/;

/** @typedef {{ id: string, profile: string, label: string }} FirmwareInfo */
/** @typedef {{ profile: string, at: number, key?: boolean } | null | undefined} Expect */

/** @param {string | null | undefined} raw @returns {FirmwareInfo} */
export function firmware(raw) {
    const id = String(raw || "").trim();
    const known = FIRMWARE[id];
    if (!id) return { id: "", profile: "", label: "" };
    return { id, profile: known ? known.profile : "", label: known ? known.label : id };
}

/** @param {{ fwRaw: string, currentProfile: string, available: boolean, expect: Expect, now: number }} o */
export function firmwareSyncTarget({ fwRaw, currentProfile, available, expect, now }) {
    const target = firmware(fwRaw).profile;
    if (!available || !target || target === currentProfile) return null;
    return ours(expect, target, now) ? null : target;
}

/** @param {FirmwareInfo | null | undefined} fw @param {string} profile */
export function kind(fw, profile) {
    if (fw && fw.id === "max-power") return "extreme";
    if (fw && fw.id === "custom") return "custom";
    return (fw && fw.profile) || (PROFILES.includes(profile) ? profile : "balanced");
}

/** @param {FirmwareInfo | null | undefined} fw @param {string} profile */
export function labelFor(fw, profile) {
    return (fw && fw.label) || LABELS[profile] || "";
}

/** @param {string | number} value */
export function profileOf(value) {
    if (typeof value === "string") return PROFILES.includes(value) ? value : "";
    return PROFILES[value] || "";
}

/** @param {Array<string | null | undefined> | null | undefined} names */
export function hasExternal(names) {
    return (names || []).some(n => !!n && !INTERNAL.test(n) && !/^(HEADLESS|FALLBACK|Virtual)/.test(n));
}

/** @param {{ onBattery: boolean, external: boolean }} o */
export function situation({ onBattery, external }) {
    if (onBattery) return "battery";
    return external ? "docked" : "balanced";
}

/** @param {string} sit @param {Record<string, string> | null | undefined} prefs */
export function wanted(sit, prefs) {
    const p = (prefs || {})[SITUATION_KEYS[sit]];
    return PROFILES.includes(p) ? p : sit === "docked" ? "performance" : sit === "battery" ? "power-saver" : "balanced";
}

/** @param {{ auto: boolean, available: boolean, sit: string, previous: string, profile: string, prefs: Record<string, string> | null | undefined }} o */
export function plan({ auto, available, sit, previous, profile, prefs }) {
    if (!auto || !available || !SITUATIONS.includes(sit)) return null;
    if (previous === sit) return null;
    const want = wanted(sit, prefs);
    return want === profile ? null : want;
}

/** @param {{ auto: boolean, available: boolean, sit: string, previous: string, profile: string, prefs: Record<string, string> | null | undefined }} o */
export function step({ auto, available, sit, previous, profile, prefs }) {
    if (!available || !SITUATIONS.includes(sit)) return { want: null, record: false };
    return {
        want: plan({ auto, available, sit, previous, profile, prefs }),
        record: sit !== previous,
    };
}

/** @param {{ auto: boolean, available: boolean, sit: string, profile: string, prefs: Record<string, string> | null | undefined, ours: boolean }} o */
export function learn({ auto, available, sit, profile, prefs, ours }) {
    if (!auto || !available || ours || !PROFILES.includes(profile) || !SITUATIONS.includes(sit)) return null;
    return wanted(sit, prefs) === profile ? null : { key: SITUATION_KEYS[sit], value: profile };
}

/** @param {Expect} expect @param {string} profile @param {number} now */
export function ours(expect, profile, now) {
    return !!expect && expect.profile === profile && now - expect.at < 4000;
}

/** @param {Expect} expect @param {string} profile @param {number} now */
export function asked(expect, profile, now) {
    return ours(expect, profile, now) && !expect?.key;
}

/** @param {{ label: string, sit: string, cause: string }} o */
export function notice({ label, sit, cause }) {
    if (!label) return null;
    return {
        kind: "profile",
        label,
        value: cause === "auto" ? SITUATION_LABELS[sit] || "" : "",
        ring: -1,
    };
}

/** @param {string} profile */
export function glyphFor(profile) {
    return profile === "performance" ? "\u{f04c5}" : profile === "power-saver" ? "\u{f032a}" : "\u{f0a7a}";
}

/** @param {string | null | undefined} powerText @param {string | null | undefined} runtimeStatus */
export function nvidiaState(powerText, runtimeStatus) {
    const d3 = (String(powerText || "").match(/Runtime D3 status:\s*([^\n]+)/) || [])[1] || "";
    const status = String(runtimeStatus || "").trim();
    if (!d3 && !status) return { id: "none", text: "" };
    if (status === "suspended") return { id: "asleep", text: "Asleep, using no power" };
    if (/^Enabled/.test(d3)) return { id: "awake", text: "Awake, sleeps when nothing uses it" };
    return { id: "stuck", text: "Can't power down on this system yet" };
}

/** @param {string | null | undefined} text */
export function gpuSession(text) {
    /** @type {Record<string, string>} */
    const kv = {};
    for (const line of String(text || "").split("\n")) {
        const i = line.indexOf("=");
        if (i > 0) kv[line.slice(0, i)] = line.slice(i + 1);
    }
    const profile = SITUATIONS.includes(kv.profile) ? kv.profile : "";
    const pci = /^[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-7]$/.test(kv.nvidia_pci || "") ? kv.nvidia_pci : "";
    const integrated = kv.igpu === "intel" || kv.igpu === "amd" ? kv.igpu : "";
    const nvidiaOutputs = (kv.nvidia_outputs || "").split(",").filter(Boolean);
    const integratedOutputs = (kv.igpu_outputs || "").split(",").filter(Boolean);
    return { profile, primary: kv.primary || "", mode: kv.mode || "auto", nvidiaPci: pci, integrated, nvidiaOutputs, integratedOutputs };
}

/** @param {string} profile @param {string} primary */
export function gpuText(profile, primary) {
    if (!profile) return "";
    if (primary === "amd") return "AMD graphics";
    if (primary === "intel") return "Intel graphics";
    if (primary === "nvidia") return "NVIDIA graphics";
    return "System default";
}

/** @param {{ mode: string, onBattery: boolean, outputs: string[], gpu: { nvidiaOutputs?: string[], integratedOutputs?: string[] } }} o */
export function gpuNext({ mode, onBattery, outputs, gpu }) {
    if (mode === "nvidia") return "docked";
    if (mode === "intel" || mode === "igpu") return onBattery ? "battery" : "balanced";
    const physical = outputs.filter(n => n && !/^(HEADLESS|FALLBACK|Virtual)/.test(n));
    if (physical.some(n => gpu.nvidiaOutputs?.includes(n))) return "docked";
    if (!physical.length || physical.some(n => !gpu.integratedOutputs?.includes(n))) return "";
    return onBattery ? "battery" : "balanced";
}

/** @param {string | null | undefined} text @param {string} key */
export function stateValue(text, key) {
    let found = "";
    for (const line of String(text || "").split("\n")) {
        if (line.startsWith(key + "=")) found = line.slice(key.length + 1).trim();
    }
    return found;
}

export const LOW = 20;

export const CRITICAL = 10;

/** @typedef {{ kind: string, level: string, pct: number, plug: boolean, tone: string, eta: number, word: string }} BatteryInfo */
/** @typedef {{ present?: boolean, laptop?: boolean, percentage?: number, state?: string, onBattery?: boolean, timeToFull?: number, timeToEmpty?: number } | null | undefined} BatteryReading */
/** @typedef {{ shown: BatteryInfo | null, pending: BatteryInfo | null, at: number } | null | undefined} BatteryHold */

/** @type {BatteryInfo} */
export const NO_BATTERY = Object.freeze({ kind: "none", level: "none", pct: 0, plug: false, tone: "ink", eta: 0, word: "" });

/** @param {unknown} value */
function percent(value) {
    const n = Number(value);
    if (!Number.isFinite(n) || n < 0) return -1;
    return Math.min(100, Math.round(n > 1 ? n : n * 100));
}

/** @param {unknown} secs */
export function span(secs) {
    const m = Math.round(Number(secs) / 60);
    if (!Number.isFinite(m) || m <= 0) return "";
    return m < 60 ? m + " min" : Math.floor(m / 60) + " h" + (m % 60 ? " " + (m % 60) + " min" : "");
}

/** @param {BatteryReading} reading @returns {BatteryInfo} */
export function battery(reading) {
    /** @type {NonNullable<BatteryReading>} */
    const r = reading || {};
    const pct = percent(r.percentage);
    if (!r.present || r.laptop === false || pct < 0) return NO_BATTERY;
    const state = String(r.state || "unknown");
    const kind = state === "charging" ? "charging" : r.onBattery === false ? "plugged" : "battery";
    const level = kind !== "battery" ? "normal" : pct <= CRITICAL ? "critical" : pct <= LOW ? "low" : "normal";
    const full = kind === "plugged" && (state === "full" || pct >= 100);
    const eta = kind === "charging" ? Math.max(0, Number(r.timeToFull) || 0) : kind === "battery" ? Math.max(0, Number(r.timeToEmpty) || 0) : 0;
    return {
        kind, level, pct, eta,
        plug: kind === "plugged",
        tone: kind === "charging" ? "positive" : level === "critical" ? "critical" : level === "low" ? "caution" : "ink",
        word: kind === "charging" ? "Charging" : kind === "plugged" ? (full ? "Charged" : "Plugged in")
            : level === "critical" ? "Battery very low" : level === "low" ? "Battery low" : "On battery",
    };
}

/** @param {unknown} fraction @returns {{ pct: number, level: string, tone: string }} */
export function accessory(fraction) {
    const pct = percent(fraction);
    if (pct < 0) return { pct: -1, level: "none", tone: "ink" };
    const level = pct <= CRITICAL ? "critical" : pct <= LOW ? "low" : "normal";
    return { pct, level, tone: level === "critical" ? "critical" : level === "low" ? "caution" : "ink" };
}

/** @param {BatteryInfo | null | undefined} info @param {string} place */
export function shows(info, place) {
    return !!info && info.kind !== "none" && place !== "minimal";
}

/** @param {BatteryInfo | null | undefined} info @param {string} place */
export function number(info, place) {
    return shows(info, place);
}

/** @param {BatteryInfo | null | undefined} info */
export function status(info) {
    if (!info || info.kind === "none") return "";
    const left = span(info.eta);
    const when = !left ? "" : info.kind === "charging" ? "full in " + left : left + " left";
    return [info.word, when].filter(x => x).join(" · ");
}

/** @param {BatteryInfo | null | undefined} info */
export function detail(info) {
    if (!info || info.kind === "none") return "";
    return info.pct + "% · " + status(info);
}

export const SETTLE_MS = 700;

/** @param {string | undefined} shownKind @param {string} rawKind */
export function holdFor(shownKind, rawKind, ms = SETTLE_MS) {
    if (!shownKind || shownKind === rawKind || shownKind === "none" || rawKind === "none" || rawKind === "charging") return 0;
    return ms;
}

/** @param {BatteryHold} held @param {BatteryInfo} raw @param {number} now @returns {NonNullable<BatteryHold>} */
export function settle(held, raw, now, ms = SETTLE_MS) {
    const shown = held && held.shown;
    if (!shown || holdFor(shown.kind, raw.kind, ms) === 0) return { shown: raw, pending: null, at: 0 };
    if (held.pending && held.pending.kind === raw.kind) {
        if (now - held.at >= ms) return { shown: raw, pending: null, at: 0 };
        return { shown, pending: raw, at: held.at };
    }
    return { shown, pending: raw, at: now };
}

export const PLUG_TURN = -45;

export const PLUG_CARD_MS = 2500;

export const PLUG_OUT_MS = 1400;

export const PLUG_WIDTH = 0.71;

export const PLUG_HEIGHT = 1.07;

export const PLUG_SAG = 0.044;

/** @param {string | undefined} kind @returns {"in" | "out" | ""} */
export function plugOf(kind) {
    return kind === "charging" || kind === "plugged" ? "in" : kind === "battery" ? "out" : "";
}

/** @typedef {{ told: string, pending: string, at: number } | null | undefined} PlugWatch */

/** @param {PlugWatch} watch @param {string} kind @param {number} now @returns {{ watch: NonNullable<PlugWatch>, fire: string }} */
export function plugNews(watch, kind, now, ms = SETTLE_MS) {
    const g = plugOf(kind);
    if (!watch || !watch.told) return { watch: { told: g, pending: "", at: 0 }, fire: "" };
    if (!g || g === watch.told) return { watch: { told: watch.told, pending: "", at: 0 }, fire: "" };
    if (watch.pending === g && now - watch.at >= ms) return { watch: { told: g, pending: "", at: 0 }, fire: g };
    if (watch.pending === g) return { watch, fire: "" };
    return { watch: { told: watch.told, pending: g, at: now }, fire: "" };
}

/** @param {BatteryInfo} info */
export function unplugMoment(info) {
    const left = span(info.eta);
    return {
        kind: "power", plug: "out", pct: info.pct, mark: "battery", glyph: "",
        label: left ? left + " left" : "On battery",
        value: info.pct + "%",
        ring: -1,
        tone: info.tone,
    };
}

/** @param {BatteryInfo} info @param {"in" | "done"} how */
export function plugCard(info, how) {
    const done = how === "done";
    const charging = info.kind === "charging";
    const left = charging ? span(info.eta) : "";
    return {
        key: "power", plug: "in", done,
        mark: charging || done ? "battery" : "plug",
        charging,
        turn: charging || done ? 0 : PLUG_TURN,
        title: done ? (info.word === "Charged" ? "Charged" : "Charge limit reached") : charging ? "Charging" : info.word,
        state: "Connected",
        detail: left ? "Full in " + left : "",
        battery: Math.max(0, Math.min(100, info.pct)) / 100,
    };
}

/** @typedef {{ supported: boolean, enabled: boolean, once: boolean, at?: number, note?: string }} ChargeLimit at: the percent it stops at (80 when left out, 0 when the computer gives no number) */
/**
 * @param {unknown} text
 * @returns {ChargeLimit}
 */
export function limitStatus(text) {
    /** @type {any} */
    let o = null;
    try { o = JSON.parse(String(text || "").trim().split("\n").pop() || ""); } catch (e) { o = null; }
    if (!o || typeof o !== "object" || o.supported !== true) return { supported: false, enabled: false, once: false };
    /** @type {ChargeLimit} */
    const s = { supported: true, enabled: o.enabled === true, once: o.once === true && o.enabled !== true };
    if (Number.isInteger(o.at) && o.at >= 0 && o.at < 100) s.at = o.at;
    if (o.note === "partly" || o.note === "forgotten") s.note = o.note;
    return s;
}

/** @param {ChargeLimit} s */
export function limitAt(s) { return s.at === undefined ? 80 : s.at; }
/** @param {ChargeLimit} s */
export function limitTitle(s) { return limitAt(s) === 80 ? "Limit charge to 80%" : "Limit charge"; }
/** @param {ChargeLimit} s */
export function limitBack(s) { return limitAt(s) ? "back to 80%" : "back to the limit"; }
/** @param {ChargeLimit} s */
export function limitMark(s) { return s.enabled && limitAt(s) ? limitAt(s) / 100 : -1; }

/** @param {ChargeLimit} s @param {boolean} [onBattery] */
export function limitDetail(s, onBattery) {
    if (s.once) return "Charging to full this time, then " + limitBack(s);
    if (s.note === "partly") return "Only one battery has the limit. Turn it on again.";
    if (s.note === "forgotten") return "The limit is off again. Some laptops forget it.";
    if (!s.enabled) return "Charges to 100%";
    const stops = limitAt(s) ? "Stops at " + limitAt(s) + "%" : "Stops before it is full";
    return stops + (onBattery ? ". Plug in to top up." : " to keep the battery healthy");
}
