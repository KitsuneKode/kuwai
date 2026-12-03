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
    return (names || []).some(n => !!n && !INTERNAL.test(n) && !/^(HEADLESS|FALLBACK)/.test(n));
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
    return { profile, primary: kv.primary || "", mode: kv.mode || "auto", nvidiaPci: pci };
}

/** @param {string} profile @param {string} primary */
export function gpuText(profile, primary) {
    if (profile === "docked") return "NVIDIA draws every screen; the laptop panel gets a copy";
    if (profile === "battery") return "Intel draws, NVIDIA sleeps";
    if (profile === "balanced") return primary === "nvidia" ? "NVIDIA draws every screen" : "Intel draws, NVIDIA sleeps until an app asks for it";
    return "";
}

/** @param {{ mode: string, onBattery: boolean, external: boolean }} o */
export function gpuNext({ mode, onBattery, external }) {
    if (mode === "nvidia") return "docked";
    if (mode === "intel") return onBattery ? "battery" : "balanced";
    return external ? "docked" : onBattery ? "battery" : "balanced";
}

/** @param {string | null | undefined} text @param {string} key */
export function stateValue(text, key) {
    let found = "";
    for (const line of String(text || "").split("\n")) {
        if (line.startsWith(key + "=")) found = line.slice(key.length + 1).trim();
    }
    return found;
}
