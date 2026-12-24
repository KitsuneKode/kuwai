// @ts-check

import { span } from "./power.mjs";

export const WAIT_MS = 90000;
export const SAME_TRIP_MS = 300000;

/**
 * @typedef {{ told: boolean, inAt: number }} Kept
 * @typedef {{ desktop: boolean, apps: string[], cardW: number, leftWh: number, drawW: number }} Report
 */

/** @param {string | null | undefined} text @returns {Kept} */
export function kept(text) {
    try {
        const d = JSON.parse(String(text || ""));
        return { told: d.told === true, inAt: Math.max(0, Number(d.inAt) || 0) };
    } catch (e) {
        return { told: false, inAt: 0 };
    }
}

/** @param {Kept} k @param {string} plug @param {number} now @returns {Kept} */
export function turn(k, plug, now) {
    if (plug === "in") return { told: k.told, inAt: k.inAt || now };
    if (plug !== "out") return k;
    const same = k.told && (!k.inAt || now - k.inAt < SAME_TRIP_MS);
    return { told: same, inAt: 0 };
}

/** @param {string} text @returns {Report | null} */
export function read(text) {
    /** @type {any} */
    let d = null;
    try { d = JSON.parse(String(text || "")); } catch (e) { return null; }
    if (!d || typeof d !== "object") return null;
    const apps = Array.isArray(d.apps) ? d.apps.map(a => String(a)).filter(a => a) : [];
    if (d.desktop !== true && !apps.length) return null;
    /** @param {any} v */
    const n = v => typeof v === "number" && Number.isFinite(v) && v > 0 ? v : 0;
    return { desktop: d.desktop === true, apps, cardW: n(d.cardW), leftWh: n(d.leftWh), drawW: n(d.drawW) };
}

/** @param {Report} r */
export function lostMinutes(r) {
    if (r.cardW < 0.5 || r.leftWh <= 0 || r.drawW < 2 || r.cardW > r.drawW * 0.8) return 0;
    const lost = (r.leftWh / (r.drawW - r.cardW) - r.leftWh / r.drawW) * 60;
    return lost < 5 ? 0 : lost < 60 ? Math.round(lost / 5) * 5 : Math.round(lost / 15) * 15;
}

/**
 * @param {Report} r
 * @param {{ names: string[], next: string }} o
 */
export function words(r, { names, next }) {
    const lost = lostMinutes(r);
    const save = lost ? "save about " + span(lost * 60).replace(/ /g, "\u00a0") : "save battery";
    const who = names.length > 2 ? names[0] + " and " + (names.length - 1) + " other apps" : names.join(" and ");
    const detail = r.desktop ? "The desktop runs on it. " + (next === "docked" ? "Set Graphics to Automatic and log out" : "Log out and in") + " to " + save
        : names.length > 1 ? who + " use it. Close them to " + save
        : who + " uses it. Close it to " + save;
    return { id: "gpu-trip", level: "warn", glyph: "graphics-card", panel: "system", roomy: true, title: "NVIDIA card stays on", detail };
}
