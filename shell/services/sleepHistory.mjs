// @ts-check
import { hoursText } from "./powerProbe.mjs";

/** @typedef {{ at: number, mode: string, secs: number, ac: boolean, pct: number, perHour: number }} Sleep */

export const COSTLY_PER_HOUR = 1.5;
export const WEEK_S = 7 * 86400;

/** @param {string | null | undefined} text @returns {Sleep[]} oldest first */
export function parse(text) {
    const lines = String(text || "").split("\n").filter(l => l.trim());
    const head = (lines.shift() || "").split("\t");
    const at = (/** @type {string[]} */ row, /** @type {string} */ name) => row[head.indexOf(name)];
    const number = (/** @type {string | undefined} */ v) => { const n = parseFloat(v || ""); return isFinite(n) ? n : -1; };
    return lines.map(l => l.split("\t")).filter(r => r.length >= head.length && number(at(r, "when")) > 0).map(r => ({
        at: number(at(r, "when")), mode: at(r, "mode") || "", secs: Math.max(0, number(at(r, "seconds"))),
        ac: at(r, "on_ac") === "1", pct: number(at(r, "battery_pct")), perHour: number(at(r, "pct_per_hour"))
    }));
}

/** @param {number} n @returns {string} */
function percent(n) { return (n < 1 && n > 0 ? "under 1" : String(Math.round(n))) + "%"; }

/** @param {Sleep[]} sleeps @returns {string} */
export function lastLine(sleeps) {
    const s = sleeps.length ? sleeps[sleeps.length - 1] : null;
    if (!s || s.secs < 60) return "";
    return hoursText(s.secs / 3600) + (s.ac ? " · plugged in" : s.pct >= 0 ? " · used " + percent(s.pct) : "");
}

/** @param {Sleep | null | undefined} s @returns {boolean} */
export function costly(s) { return !!s && !s.ac && s.secs >= 3600 && s.pct >= 5 && s.perHour >= COSTLY_PER_HOUR; }

/**
 * @param {Sleep[]} sleeps @param {number} toldAt seconds @param {number} nowS
 * @returns {{ at: number, title: string, sub: string } | null}
 */
export function news(sleeps, toldAt, nowS) {
    const s = sleeps.length ? sleeps[sleeps.length - 1] : null;
    if (!s || !costly(s) || nowS - s.at > 900 || nowS - (toldAt || 0) < WEEK_S) return null;
    return { at: s.at, title: "Sleep used " + percent(s.pct) + " of the battery",
             sub: percent(s.perHour) + " an hour, usually under 1%" };
}
