// @ts-check
import { KEY, MOD, chorded, move, navigates, printable } from "../../services/keynav.mjs";

/**
 * @typedef {{ key: number, modifiers: number, text: string }} Press
 * @typedef {"" | "next" | "previous" | "close" | "type" | "menu-first" | "menu-last" | "cards-first" | "cards-last"} Step
 */

/** @param {Press} e @returns {"" | "next" | "previous"} */
function tab(e) {
    if (e.key === KEY.Backtab || (e.key === KEY.Tab && e.modifiers & MOD.Shift)) return "previous";
    return e.key === KEY.Tab ? "next" : "";
}

/**
 * @param {Press} e
 * @param {{ empty: boolean, open: boolean, cards: number }} at
 * @returns {Step}
 */
export function fromField(e, at) {
    if (chorded(e.modifiers)) return "";
    const by = tab(e);
    if (by) return by;
    if (at.open) {
        if (e.key === KEY.Escape) return "close";
        if (e.key === KEY.Down) return "menu-first";
        if (e.key === KEY.Up) return "menu-last";
        return printable(e.text, e.modifiers) ? "type" : "";
    }
    if (!at.empty || at.cards < 1) return "";
    return e.key === KEY.Down ? "cards-first" : e.key === KEY.Up ? "cards-last" : "";
}

/** @param {number} at @param {boolean[]} able @param {number} home @returns {number} */
export function stop(at, able, home) {
    return able[at] ? at : able[home] ? home : able.indexOf(true);
}

/** @param {number} key @param {number} at @param {boolean[]} able @returns {number} */
export function across(key, at, able) {
    return move(key, at, able.length, { axis: "horizontal", skip: i => !able[i] });
}

/** @param {Press} e @param {number} at @param {number} count @returns {number | "leave" | null} */
export function down(e, at, count) {
    if (chorded(e.modifiers) || !navigates(e.key)) return null;
    if (e.key === KEY.Down && at >= count - 1) return "leave";
    return move(e.key, at, count);
}

/** @param {Press} e @param {boolean} open @returns {boolean | null} */
export function fold(e, open) {
    if (chorded(e.modifiers)) return null;
    if (!open) return e.key === KEY.Right ? true : null;
    return e.key === KEY.Left || e.key === KEY.Escape ? false : null;
}

/** @param {string[]} keys @param {number} held @param {string[]} kept @returns {number} */
export function heir(keys, held, kept) {
    for (let i = held; i < keys.length; i++) if (kept.includes(keys[i])) return i;
    for (let i = held - 1; i >= 0; i--) if (kept.includes(keys[i])) return i;
    return -1;
}

/** @param {Press} e @param {number} at @param {number} count @returns {number | "close" | "next" | "previous" | null} */
export function inMenu(e, at, count) {
    if (chorded(e.modifiers)) return null;
    if (e.key === KEY.Escape) return "close";
    const by = tab(e);
    if (by) return by;
    return navigates(e.key) ? move(e.key, at, count, { wrap: true }) : null;
}

/**
 * @param {{ armed: boolean, key: number }} state
 * @param {number} key
 * @param {boolean} repeat
 * @returns {{ armed: boolean, key: number, eaten: boolean }}
 */
export function waking(state, key, repeat) {
    if (state.armed) return { armed: false, key, eaten: true };
    if (repeat && state.key === key) return { armed: false, key, eaten: true };
    return { armed: false, key: 0, eaten: false };
}
