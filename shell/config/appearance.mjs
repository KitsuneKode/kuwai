// @ts-check
import { contrastRatio, oklch, oklchHex, rgbOf } from "./dictationPalette.mjs";

/** @typedef {{ r: number, g: number, b: number, a?: number }} Rgba */
/** @typedef {string | Rgba} Colour */

export const MODES = ["dark", "light", "auto"];
export const DAY_GROUND = "#e3e3e3";
export const DAY_PAPER = "#f6f6f6";
export const NIGHT_GROUND = "#2c2c2e";
export const INK_TURN = { from: 0.4, to: 0.6 };

/** @param {unknown} mode @param {boolean} daylight @returns {boolean} */
export function wantsLight(mode, daylight) {
    return mode === "light" || (mode === "auto" && daylight === true);
}

/** @param {number} day @returns {number} */
export function inkTurn(day) {
    const t = Math.max(0, Math.min(1, (day - INK_TURN.from) / (INK_TURN.to - INK_TURN.from)));
    return t * t * (3 - 2 * t);
}

/** @param {number} a @param {number} b @param {number} t @returns {number} */
export function between(a, b, t) {
    return t <= 0 ? a : t >= 1 ? b : a + (b - a) * t;
}

/** @param {Colour} c @param {number} target @param {string} ground @returns {string} */
function deepen(c, target, ground) {
    const own = "#" + rgbOf(c).map(v => Math.round(v * 255).toString(16).padStart(2, "0")).join("");
    if (contrastRatio(own, ground) >= target) return own;
    const tone = oklch(c);
    const chroma = tone.C < 0.02 ? 0 : tone.C;
    let lo = 0, hi = tone.L;
    for (let i = 0; i < 12; i++) {
        const mid = (lo + hi) / 2;
        if (contrastRatio(oklchHex(mid, chroma, tone.h), ground) >= target) lo = mid; else hi = mid;
    }
    return oklchHex(lo, chroma, tone.h);
}

/** @param {Colour} c @param {boolean} [strong] @returns {string} */
export function dayInk(c, strong) { return deepen(c, strong ? 7 : 4.5, DAY_GROUND); }

/** @param {Colour} c @param {number} [target] @returns {string} */
export function nightInk(c, target = 7) {
    const own = "#" + rgbOf(c).map(v => Math.round(v * 255).toString(16).padStart(2, "0")).join("");
    if (contrastRatio(own, NIGHT_GROUND) >= target) return own;
    const tone = oklch(c);
    const chroma = tone.C < 0.02 ? 0 : tone.C;
    let lo = tone.L, hi = 1;
    for (let i = 0; i < 12; i++) {
        const mid = (lo + hi) / 2;
        if (contrastRatio(oklchHex(mid, chroma, tone.h), NIGHT_GROUND) >= target) hi = mid; else lo = mid;
    }
    return oklchHex(hi, chroma, tone.h);
}

/** @param {Colour} c @param {boolean} [strong] @returns {string} */
export function dayFill(c, strong) {
    const tone = oklch(c);
    const chroma = tone.C < 0.02 ? 0 : tone.C * 1.3;
    const target = strong ? 4.5 : 3;
    let lo = 0, hi = 1;
    for (let i = 0; i < 12; i++) {
        const mid = (lo + hi) / 2;
        if (contrastRatio(oklchHex(mid, chroma, tone.h), DAY_PAPER) >= target) lo = mid; else hi = mid;
    }
    return oklchHex(lo, chroma, tone.h);
}

export const DAY_MARKS = ["anthropic", "auggie", "bun", "cursor", "devin", "factorydroid", "fx", "goose", "grok", "junie",
    "kilo", "kimi", "kittymux", "mistralvibe", "nextdotjs", "openai", "opencode", "pi", "qwen"];

/** @param {string} url @returns {string} */
export function dayMark(url) {
    return url.replace(/\/assets\/brands\/([a-z]+)\.svg$/, (path, name) =>
        DAY_MARKS.includes(name) ? "/assets/brands/day/" + name + ".svg" : path);
}

/** @param {string} html @returns {string} */
export function dayMarkup(html) {
    return html.replace(/(background-color:\s*)?(#[0-9a-fA-F]{6})\b/g, (_, ground, hex) => {
        if (ground) return ground + "#ececec";
        const tone = oklch(hex);
        return tone.C < 0.03 && tone.L > 0.7 ? "#1f1f1f" : dayInk(hex);
    });
}

/** @param {string} text @returns {any} */
export function sunRead(text) {
    try {
        const data = JSON.parse(String(text).trim().split("\n").pop() || "");
        return data && (data.phase === "day" || data.phase === "night") ? data : null;
    } catch (e) { return null; }
}
