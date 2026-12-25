// @ts-check

/** @typedef {{ id: string, name: string, current: string, next: string, needsReboot: boolean }} FirmwareUpdate */
/** @typedef {{ state: string, label: string, code: number }} FirmwareJob */

export const NAME_MAX = 80;
export const VERSION_MAX = 40;
export const LIST_MAX = 20;
export const DEVICE_ID = /^[0-9a-f]{40}$/;
export const STALE_MS = 6 * 3600 * 1000;

const CONTROL = /[\u0000-\u001f\u007f-\u009f​-‏‪-‮⁠-⁩﻿]/g;

/** @param {unknown} value @param {number} max @returns {string} */
export function plain(value, max) {
    if (typeof value !== "string" && typeof value !== "number") return "";
    const s = String(value).replace(CONTROL, " ").replace(/\s+/g, " ").trim();
    if (s.length <= max) return s;
    return s.slice(0, Math.max(0, max - 1)).replace(/\s+$/, "") + "…";
}

/** @param {unknown} flags @returns {string[]} */
function flagList(flags) {
    return Array.isArray(flags) ? flags.filter(f => typeof f === "string") : [];
}

/** @param {unknown} text @returns {FirmwareUpdate[]} */
export function parse(text) {
    /** @type {any} */
    let doc = null;
    try { doc = JSON.parse(String(text || "")); } catch (e) { return []; }
    const devices = doc && typeof doc === "object" && Array.isArray(doc.Devices) ? doc.Devices : [];
    /** @type {FirmwareUpdate[]} */
    const out = [];
    const seen = new Set();
    for (const d of devices) {
        if (!d || typeof d !== "object" || out.length >= LIST_MAX) continue;
        const id = typeof d.DeviceId === "string" ? d.DeviceId.trim().toLowerCase() : "";
        if (!DEVICE_ID.test(id) || seen.has(id)) continue;
        const releases = Array.isArray(d.Releases) ? d.Releases.filter((/** @type {any} */ r) => r && typeof r === "object") : [];
        const next = releases.length ? plain(releases[0].Version, VERSION_MAX) : "";
        if (!next) continue;
        const flags = flagList(d.Flags);
        seen.add(id);
        out.push({
            id,
            name: plain(d.Name, NAME_MAX) || "Unnamed device",
            current: plain(d.Version, VERSION_MAX),
            next,
            needsReboot: flags.indexOf("needs-reboot") >= 0 || flags.indexOf("needs-shutdown") >= 0
        });
    }
    return out;
}

/** @returns {string[]} */
export function checkArgs() {
    return ["sh", "-c", 'timeout 90 fwupdmgr refresh >/dev/null 2>&1 </dev/null; exec "$@"', "sh",
        "fwupdmgr", "get-updates", "--json", "--no-unreported-check", "--no-metadata-check"];
}

/** @param {string} job @param {unknown} id @returns {string[]} */
export function applyArgs(job, id) {
    if (typeof id !== "string" || !DEVICE_ID.test(id)) return [];
    return [job, "start", "firmware", id, "--", "fwupdmgr", "update", id,
        "--assume-yes", "--no-reboot-check", "--no-unreported-check", "--no-metadata-check", "--no-security-fix"];
}

/** @param {number} at @param {number} now @param {boolean} onBattery @param {boolean} force @returns {boolean} */
export function due(at, now, onBattery, force) {
    if (onBattery) return false;
    return force || !at || now - at >= STALE_MS;
}

/** @param {unknown} text @returns {boolean} */
export function started(text) {
    try {
        const r = JSON.parse(String(text || ""));
        return !!(r && (r.ok || r.busy));
    } catch (e) { return false; }
}

/** @param {FirmwareJob} job @param {FirmwareUpdate[]} list @returns {{ ok: boolean, restart: boolean, note: string }} */
export function outcome(job, list) {
    const dev = (list || []).find(d => d.id === job.label) || null;
    const name = dev ? dev.name : "the device";
    if (job.state === "lost") return { ok: false, restart: false, note: "The firmware update for " + name + " stopped before it finished." };
    if (job.code === 0 && dev && dev.needsReboot) return { ok: true, restart: true, note: "Restart to finish updating " + name + "." };
    if (job.code === 0) return { ok: true, restart: false, note: name.charAt(0).toUpperCase() + name.slice(1) + " firmware is updated." };
    if (job.code === 2) return { ok: true, restart: false, note: name.charAt(0).toUpperCase() + name.slice(1) + " firmware was already up to date." };
    return { ok: false, restart: false, note: "Couldn't update the firmware for " + name + ". Try again when you're ready." };
}
