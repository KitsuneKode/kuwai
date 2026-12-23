// @ts-check

import * as Sizes from "./sizes.mjs";

/**
 * @typedef {{ packageW: number | null, platformW: number | null, pl1W: number | null, pl2W: number | null,
 *   cores: number, threads: number, pThreads: number, eThreads: number, pCores: number, eCores: number, pGhz: number | null, eGhz: number | null,
 *   undervolt: Record<string, number>, scheduler: string, profile: string, throttleCount: number | null, throttleIncreased: boolean }} Cpu
 * @typedef {{ name: string, powerW: number | null, vramUsedMb: number | null, vramTotalMb: number | null,
 *   clockMHz: number | null, memClockMHz: number | null, tempC: number | null }} Smi
 * @typedef {{ present: boolean, status: string, powerState: string, asleepPct: number | null,
 *   connectors: string[], holders: string[], smi: Smi | null }} Gpu
 * @typedef {{ present: boolean, capacity: number | null, status: string, powerW: number | null,
 *   healthPct: number | null, cycles: number | null, hoursRemaining: number | null, conservationMode: boolean | null }} Bat
 * @typedef {{ name: string, perSec: number }} Wakeup
 * @typedef {{ cpu: Cpu, gpu: Gpu, battery: Bat, wakeups: Wakeup[] }} Frame
 * @typedef {{ label: string, value: string, tone: string }} Row
 */

const MINUS = "−";

/** @param {any} v @returns {number | null} */
function num(v) {
    const n = typeof v === "number" ? v : typeof v === "string" && v.trim() !== "" ? Number(v) : NaN;
    return Number.isFinite(n) ? n : null;
}

/** @param {any} v @returns {string} */
function str(v) { return typeof v === "string" ? v.trim() : ""; }

/** @param {any} v @returns {string[]} */
function names(v) { return Array.isArray(v) ? v.map(str).filter(x => x !== "") : []; }

/** @param {any} o @returns {any} */
function obj(o) { return o && typeof o === "object" && !Array.isArray(o) ? o : {}; }

/**
 * One line of `kuwai-power-probe --stream`, every field checked; null for anything that isn't a frame.
 * @param {string} line
 * @returns {Frame | null}
 */
export function parse(line) {
    /** @type {any} */
    let o = null;
    try { o = JSON.parse(String(line || "")); } catch (e) { return null; }
    if (!o || typeof o !== "object" || Array.isArray(o) || !o.cpu || typeof o.cpu !== "object") return null;
    const c = obj(o.cpu), g = obj(o.gpu), b = obj(o.battery);
    /** @type {Record<string, number>} */
    const uv = {};
    for (const [k, v] of Object.entries(obj(c.undervolt))) {
        const n = num(v);
        if (n !== null) uv[k] = n;
    }
    const s = g.smi && typeof g.smi === "object" ? g.smi : null;
    return {
        cpu: {
            packageW: num(c.packageW), platformW: num(c.platformW), pl1W: num(c.pl1W), pl2W: num(c.pl2W),
            pCores: Math.max(0, num(c.pCores) || 0), eCores: Math.max(0, num(c.eCores) || 0),
            cores: num(c.cores) || 0, threads: num(c.threads) || 0,
            pThreads: num(c.pThreads) || 0, eThreads: num(c.eThreads) || 0,
            pGhz: num(c.pGhz), eGhz: num(c.eGhz), undervolt: uv,
            scheduler: str(c.scheduler), profile: str(c.profile), throttleCount: num(c.throttleCount),
            throttleIncreased: c.throttleIncreased === true
        },
        gpu: {
            present: g.present === true, status: str(g.status), powerState: str(g.powerState), asleepPct: num(g.asleepPct),
            connectors: names(g.connectors), holders: names(g.holders),
            smi: s ? {
                name: str(s.name), powerW: num(s.powerW), vramUsedMb: num(s.vramUsedMb), vramTotalMb: num(s.vramTotalMb),
                clockMHz: num(s.clockMHz), memClockMHz: num(s.memClockMHz), tempC: num(s.tempC)
            } : null
        },
        battery: {
            present: b.present === true, capacity: num(b.capacity), status: str(b.status), powerW: num(b.powerW),
            healthPct: num(b.healthPct), cycles: num(b.cycles), hoursRemaining: num(b.hoursRemaining),
            conservationMode: typeof b.conservationMode === "boolean" ? b.conservationMode : null
        },
        wakeups: (Array.isArray(o.wakeups) ? o.wakeups : [])
            .map(/** @param {any} w */ w => ({ name: str(w && w.name), perSec: num(w && w.perSec) || 0 }))
            .filter(/** @param {Wakeup} w */ w => w.name !== "" && w.perSec > 0)
    };
}

/** @param {number | null} w @returns {string} */
export function watts(w) {
    if (w === null || !(w >= 0)) return "–";
    return (w < 10 ? (Math.round(w * 10) / 10).toFixed(1) : String(Math.round(w))) + " W";
}

/** @param {number | null} g @returns {string} */
export function ghz(g) { return g === null || !(g > 0) ? "–" : g.toFixed(2) + " GHz"; }

/** @param {number} v @returns {string} */
function signed(v) { const r = Math.round(v); return r < 0 ? MINUS + Math.abs(r) : r > 0 ? "+" + r : "0"; }

const PLANES = [["CPU", "Core"], ["CPU Cache", "Cache"], ["GPU", "iGPU"], ["System Agent", "SA"], ["Analog I/O", "I/O"]];

/**
 * The undervolt as set in intel-undervolt: "Core −85 · Cache −75 · iGPU −35 mV"; "" when nothing is offset.
 * @param {Record<string, number>} uv
 */
export function undervoltLine(uv) {
    const m = uv || {};
    const known = PLANES.filter(([k]) => typeof m[k] === "number" && Math.round(m[k]) !== 0).map(([k, label]) => label + " " + signed(m[k]));
    const rest = Object.keys(m).filter(k => !PLANES.some(([p]) => p === k) && Math.round(m[k]) !== 0).map(k => k + " " + signed(m[k]));
    const all = known.concat(rest);
    return all.length ? all.join(" · ") + " mV" : "";
}

/** @param {Record<string, number>} uv */
export function undervolted(uv) { return undervoltLine(uv) !== ""; }

/**
 * How far the package is into its sustained limit (PL1), 0–1; 0 when either is unknown.
 * @param {number | null} packageW @param {number | null} pl1W
 */
export function limitRatio(packageW, pl1W) {
    if (packageW === null || pl1W === null || !(pl1W > 0) || !(packageW >= 0)) return 0;
    return Math.max(0, Math.min(1, packageW / pl1W));
}

/** @param {Cpu} c */
export function limitsLine(c) {
    const bits = [];
    if (c.pl1W !== null && c.pl1W > 0) bits.push("Sustained " + watts(c.pl1W));
    if (c.pl2W !== null && c.pl2W > 0) bits.push("burst " + watts(c.pl2W));
    return bits.join(" · ");
}

/** @param {Cpu} c */
export function clocksLine(c) {
    const bits = [];
    if (c.pCores > 0 || c.pThreads > 0) bits.push((c.pCores || c.pThreads) + (c.pCores ? " P " : " P threads ") + ghz(c.pGhz));
    if (c.eCores > 0 || c.eThreads > 0) bits.push((c.eCores || c.eThreads) + (c.eCores ? " E " : " E threads ") + ghz(c.eGhz));
    return bits.join(" · ");
}

/** @param {string} s */
export function schedulerName(s) {
    const v = str(s).toLowerCase();
    if (v === "" || v === "cfs" || v === "eevdf") return "EEVDF";
    return v.startsWith("scx_") ? v : "scx_" + v;
}

/** @param {string} p */
export function profileName(p) {
    const v = str(p).replace(/[-_]+/g, " ");
    if (v === "") return "";
    if (v === "low power") return "Low power";
    return v.charAt(0).toUpperCase() + v.slice(1);
}

/** @param {number | null} n */
export function throttleText(n) {
    if (n === null || n < 0) return "Not reported";
    return n === 0 ? "None recorded since boot" : "Highest counter since boot: " + n;
}

/** @param {Cpu} c @param {number} tempC @param {string} tempTone @returns {Row[]} */
export function cpuRows(c, tempC, tempTone) {
    /** @type {Row[]} */
    const rows = [];
    const clocks = clocksLine(c);
    if (c.threads > 0) rows.push({ label: "CPU", value: (c.cores > 0 ? c.cores + (c.cores === 1 ? " core · " : " cores · ") : "") + c.threads + (c.threads === 1 ? " thread" : " threads"), tone: "" });
    if (clocks) rows.push({ label: "Clocks", value: clocks, tone: "" });
    const offsets = undervoltLine(c.undervolt);
    if (offsets) rows.push({ label: "Configured offsets", value: offsets, tone: "" });
    rows.push({ label: "Scheduler", value: schedulerName(c.scheduler), tone: "" });
    const profile = profileName(c.profile);
    if (profile) rows.push({ label: "Platform profile", value: profile, tone: "" });
    rows.push({ label: "Throttling", value: c.throttleIncreased ? "Recorded since last reading" : throttleText(c.throttleCount), tone: c.throttleIncreased ? "warn" : "" });
    if (tempC > 0) rows.push({ label: "Temperature", value: Math.round(tempC) + "°", tone: tempTone === "hot" ? "bad" : tempTone === "warm" ? "warn" : "" });
    return rows;
}

/** @param {Gpu} g */
export function gpuAsleep(g) { return g.status === "suspended"; }

/**
 * The dGPU's state in a few words: "Asleep · D3cold · 0 W", "Awake · 4.6 W".
 * @param {Gpu} g
 */
export function gpuState(g) {
    if (!g.present) return "No discrete GPU";
    if (gpuAsleep(g)) return g.powerState === "D3cold" ? "Asleep · D3cold · 0 W" : g.powerState ? "Asleep · " + g.powerState : "Asleep";
    if (g.status !== "active") return "Not reported";
    return g.smi && g.smi.powerW !== null ? "Awake · " + watts(g.smi.powerW) : "Awake";
}

/** @param {string[]} list @param {number} max */
function some(list, max) {
    return list.length <= max ? list.join(", ") : list.slice(0, max).join(", ") + " +" + (list.length - max);
}

/**
 * Why the dGPU is awake, from what was measured: a screen on one of its ports, and who holds /dev/nvidia*.
 * @param {Gpu} g
 * @returns {string[]}
 */
export function whyAwake(g) {
    if (!g.present || gpuAsleep(g)) return [];
    const out = [];
    if (g.connectors.length) out.push(g.connectors.join(" and ") + (g.connectors.length === 1 ? " on its port" : " on its ports"));
    if (g.holders.length) out.push("Held open by " + some(g.holders, 4));
    return out;
}

/** @param {number | null} mib */
function vram(mib) { return mib === null ? "–" : Sizes.bytes(Sizes.fromMiB(mib)); }

/** @param {Gpu} g @param {boolean} onBattery @returns {Row[]} */
export function gpuRows(g, onBattery) {
    /** @type {Row[]} */
    const rows = [];
    if (!g.present) return rows;
    const asleep = gpuAsleep(g);
    const tone = !asleep && onBattery ? "warn" : "";
    if (asleep) rows.push({ label: "Why it sleeps", value: "Nothing is using it", tone: "" });
    else if (!g.connectors.length && !g.holders.length) rows.push({ label: "Why it's awake", value: "Not reported", tone: tone });
    if (!asleep && g.connectors.length) rows.push({ label: "Display", value: g.connectors.join(" and ") + (g.connectors.length === 1 ? " on its port" : " on its ports"), tone: tone });
    if (!asleep && g.holders.length) rows.push({ label: "Held open by", value: some(g.holders, 4), tone: tone });
    if (g.asleepPct !== null) rows.push({ label: "Asleep", value: Math.round(g.asleepPct) + "% of the time since boot", tone: "" });
    const s = g.smi;
    if (!asleep && s) {
        if (s.vramTotalMb !== null && s.vramTotalMb > 0) rows.push({ label: "VRAM", value: vram(s.vramUsedMb) + " of " + vram(s.vramTotalMb), tone: "" });
        const clocks = [s.clockMHz !== null ? "Core " + Math.round(s.clockMHz) : "", s.memClockMHz !== null ? "memory " + Math.round(s.memClockMHz) : ""].filter(x => x);
        if (clocks.length) rows.push({ label: "Clocks", value: clocks.join(" · ") + " MHz", tone: "" });
        if (s.tempC !== null && s.tempC > 0) rows.push({ label: "Temperature", value: Math.round(s.tempC) + "°", tone: s.tempC >= 87 ? "bad" : s.tempC >= 80 ? "warn" : "" });
    }
    return rows;
}

/** @param {number | null} h */
export function hoursText(h) {
    if (h === null || !(h > 0)) return "";
    const total = Math.round(h * 60);
    const hh = Math.floor(total / 60), mm = total % 60;
    return hh > 0 ? hh + " h " + String(mm).padStart(2, "0") + " min" : mm + " min";
}

/**
 * What the battery is doing, in the words that fit its state.
 * @param {Bat} b
 * @returns {{ mode: string, title: string, detail: string }}
 */
export function batteryState(b) {
    if (!b.present) return { mode: "none", title: "No battery", detail: "" };
    const st = b.status.toLowerCase();
    const left = hoursText(b.hoursRemaining);
    if (st === "discharging") return { mode: "draining", title: "On battery" + (b.powerW !== null && b.powerW > 0 ? " · " + watts(b.powerW) : ""), detail: left ? left + " left at this draw" : "" };
    if (st === "charging") return { mode: "charging", title: "Charging" + (b.powerW !== null && b.powerW > 0 ? " · " + watts(b.powerW) : ""), detail: left ? left + " to full" : "" };
    if (st === "full") return { mode: "full", title: "Full", detail: "Plugged in" };
    if (b.conservationMode === true) return { mode: "held", title: "Held at 80%", detail: "Plugged in, not charging past 80%" };
    return { mode: "idle", title: "Plugged in", detail: "Not charging" };
}

/** @param {Bat} b */
export function healthLine(b) {
    const bits = [];
    if (b.healthPct !== null && b.healthPct > 0) bits.push((Math.round(b.healthPct * 10) / 10) + "% of design");
    if (b.cycles !== null && b.cycles >= 0) bits.push(b.cycles + (b.cycles === 1 ? " cycle" : " cycles"));
    return bits.join(" · ");
}

/** @param {Wakeup[]} list @param {number} [max] */
export function wakeupsLine(list, max) {
    return (list || []).slice(0, max || 3).map(w => w.name + " " + Math.round(w.perSec) + "/s").join(" · ");
}

/** @param {Bat} b @param {Wakeup[]} wakeups @param {string} [lastSleep] @returns {Row[]} */
export function batteryRows(b, wakeups, lastSleep) {
    /** @type {Row[]} */
    const rows = [];
    if (!b.present) return rows;
    const health = healthLine(b);
    if (health) rows.push({ label: "Health", value: health, tone: b.healthPct !== null && b.healthPct < 80 ? "warn" : "" });
    if (b.powerW !== null) rows.push({ label: b.status.toLowerCase() === "charging" ? "Charging at" : "Draw", value: watts(b.powerW), tone: "" });
    if (lastSleep) rows.push({ label: "Last sleep", value: lastSleep, tone: "" });
    const wake = wakeupsLine(wakeups);
    if (wake) rows.push({ label: "Top wakeups", value: wake, tone: "" });
    return rows;
}

/**
 * One grounded line of what is saving power right now, only from what was read: never an estimate.
 * @param {Frame | null} f
 */
export function savings(f) {
    if (!f) return "";
    const bits = [];
    if (f.gpu.present && gpuAsleep(f.gpu)) bits.push("dGPU asleep");
    if (f.battery.present && f.battery.conservationMode === true) bits.push("80% limit active");
    if (undervolted(f.cpu.undervolt)) bits.push("Offsets configured, not verified");
    return bits.join(" · ");
}

/**
 * The quiet line a card shows while the pointer rests on it.
 * @param {string} kind
 */
export function teaser(kind) {
    return kind === "cpu" ? "Watts, undervolt and clocks"
         : kind === "gpu" ? "Why it's awake, power and clocks"
         : kind === "battery" ? "Health, cycles and charge limit" : "";
}

/** @param {string} kind */
export function title(kind) { return kind === "cpu" ? "CPU" : kind === "gpu" ? "GPU" : kind === "battery" ? "Battery" : ""; }

/**
 * The detail views that exist on this machine, in key order (1, 2, 3).
 * @param {{ gpu: boolean, battery: boolean }} has
 */
export function kinds(has) {
    return ["cpu"].concat(has.gpu ? ["gpu"] : [], has.battery ? ["battery"] : []);
}

/**
 * The view a number key jumps to, or "" when there is none.
 * @param {string[]} available @param {number} n 1-based
 */
export function kindAt(available, n) { return n >= 1 && n <= available.length ? available[n - 1] : ""; }
