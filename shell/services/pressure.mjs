// @ts-check
import { bytes, fromMiB } from "./sizes.mjs";

export const START_PCT = 10;
export const EASED_PCT = 4;
export const AGAIN_MS = 30 * 60 * 1000;
export const GLYPH = "\u{f035b}";

/** @typedef {{ on: boolean, quiet: boolean, toldAt: number }} Stall */
/** @typedef {{ app: string, bytes: number }} Holder */

/**
 * The kernel's own measure of time in which every program waited for memory, over ten and sixty seconds.
 * @param {unknown} text
 * @returns {{ now: number, minute: number } | null}
 */
export function full(text) {
    const m = /^full avg10=(\d+(?:\.\d+)?) avg60=(\d+(?:\.\d+)?)/m.exec(String(text || ""));
    return m ? { now: Number(m[1]), minute: Number(m[2]) } : null;
}

/** @returns {Stall} */
export function calm() {
    return { on: false, quiet: false, toldAt: 0 };
}

/**
 * On after a bad minute that is still going on, off once a whole minute has eased.
 * @param {Stall} was
 * @param {{ now: number, minute: number } | null} reading
 * @param {number} at
 * @returns {Stall}
 */
export function step(was, reading, at) {
    if (!reading) return was.on ? { on: false, quiet: false, toldAt: was.toldAt } : was;
    if (was.on) return reading.minute < EASED_PCT ? { on: false, quiet: false, toldAt: was.toldAt } : was;
    if (reading.minute < START_PCT || reading.now < EASED_PCT) return was;
    const quiet = was.toldAt > 0 && at - was.toldAt < AGAIN_MS;
    return { on: true, quiet, toldAt: quiet ? was.toldAt : at };
}

/**
 * The app that holds the most, what it has in swap included.
 * @param {unknown} text
 * @returns {Holder | null}
 */
export function holder(text) {
    /** @type {unknown} */
    let list = null;
    try { list = JSON.parse(String(text || "")); } catch (e) { return null; }
    if (!Array.isArray(list)) return null;
    /** @type {Holder | null} */
    let most = null;
    for (const a of list) {
        if (!a || typeof a.app !== "string" || a.app === "") continue;
        const held = fromMiB((Number(a.mb) || 0) + (Number(a.swapMb) || 0));
        if (held > 0 && (!most || held > most.bytes)) most = { app: a.app, bytes: held };
    }
    return most;
}

/**
 * @param {Holder | null} most
 * @param {boolean} quiet
 * @param {boolean} crit
 */
export function alert(most, quiet, crit) {
    return {
        id: "pressure", level: crit ? "crit" : "warn", glyph: GLYPH, panel: "system", quiet,
        title: "Memory is running short",
        detail: most ? most.app + " holds the most, " + bytes(most.bytes) : "Close an app you don't need",
    };
}
