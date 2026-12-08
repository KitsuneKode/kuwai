// @ts-check

/** @typedef {string | { r: number, g: number, b: number }} Colour */
/** @typedef {{ L: number, C: number, h: number }} Lch */

/** @param {number} v */
function clamp01(v) { return Math.max(0, Math.min(1, v)); }

/** @param {number} v */
function toLinear(v) { return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); }

/** @param {number} v */
function toGamma(v) { return v <= 0.0031308 ? v * 12.92 : 1.055 * Math.pow(v, 1 / 2.4) - 0.055; }

/** @param {Colour} c @returns {[number, number, number]} */
export function rgbOf(c) {
    if (c && typeof c === 'object') return [clamp01(Number(c.r) || 0), clamp01(Number(c.g) || 0), clamp01(Number(c.b) || 0)];
    const m = /^#(?:[0-9a-f]{2})?([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})$/i.exec(String(c || '').trim());
    if (!m) return [0, 0, 0];
    return [parseInt(m[1], 16) / 255, parseInt(m[2], 16) / 255, parseInt(m[3], 16) / 255];
}

/** @param {number[]} rgb @returns {string} */
function hexOf(rgb) {
    return '#' + rgb.map(v => Math.round(clamp01(v) * 255).toString(16).padStart(2, '0')).join('');
}

/** @param {Colour} c @returns {Lch} */
export function oklch(c) {
    const [r, g, b] = rgbOf(c).map(toLinear);
    const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    const L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s;
    const A = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
    const B = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
    const C = Math.hypot(A, B);
    return { L, C, h: C < 1e-6 ? 0 : (Math.atan2(B, A) * 180 / Math.PI + 360) % 360 };
}

/** @param {number} L @param {number} C @param {number} h @returns {number[]} */
function linearOf(L, C, h) {
    const t = h * Math.PI / 180, A = C * Math.cos(t), B = C * Math.sin(t);
    const l = (L + 0.3963377774 * A + 0.2158037573 * B) ** 3;
    const m = (L - 0.1055613458 * A - 0.0638541728 * B) ** 3;
    const s = (L - 0.0894841775 * A - 1.2914855480 * B) ** 3;
    return [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s];
}

/** @param {number} L @param {number} C @param {number} h @returns {string} */
export function oklchHex(L, C, h) {
    const l = clamp01(L), hue = ((h % 360) + 360) % 360;
    const fits = (/** @type {number} */ c) => linearOf(l, c, hue).every(v => v >= -1e-4 && v <= 1 + 1e-4);
    let lo = 0, hi = Math.max(0, C);
    if (!fits(hi)) {
        for (let i = 0; i < 24; i++) {
            const mid = (lo + hi) / 2;
            if (fits(mid)) lo = mid; else hi = mid;
        }
        hi = lo;
    }
    return hexOf(linearOf(l, hi, hue).map(v => toGamma(clamp01(v))));
}

/** @param {Colour} c @returns {number} */
export function luminance(c) {
    const [r, g, b] = rgbOf(c).map(toLinear);
    return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

/** @param {Colour} a @param {Colour} b @returns {number} */
export function contrastRatio(a, b) {
    const la = luminance(a), lb = luminance(b);
    return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
}

/** @param {number} a @param {number} b @returns {number} */
export function hueGap(a, b) {
    const d = Math.abs((((a - b) % 360) + 360) % 360);
    return Math.min(d, 360 - d);
}

/** @param {number} from @param {number} to @returns {number} */
function hueToward(from, to) {
    const d = ((((to - from) % 360) + 540) % 360) - 180;
    return d >= 0 ? 1 : -1;
}

export const ISLAND_GROUND = '#0f0f0f';
export const TONE_L = { min: 0.76, max: 0.86 };
export const TONE_C = { min: 0.085, max: 0.15, grey: 0.03 };
export const GREY_TONE = { C: 0.06, h: 250 };
export const SEMANTIC_GAP = 26;
export const COMMAND_TURN = 52;
export const COMMAND_POLE = 290;

/** @param {number} hue @param {number[]} away @param {number} gap @param {number} [dir] @returns {number} */
export function clearHue(hue, away, gap, dir) {
    let h = ((hue % 360) + 360) % 360, way = dir || 0;
    for (let i = 0; i < away.length * 2 + 1; i++) {
        const near = away.find(a => hueGap(h, a) < gap - 1e-9);
        if (near === undefined) return h;
        if (!way) way = hueToward(near, h);
        h = (((near + way * gap) % 360) + 360) % 360;
    }
    return h;
}

/**
 * @param {Colour} accent
 * @param {{ done: Colour, warn: Colour, bad: Colour }} semantic
 * @returns {{ listening: string, writing: string, private: string, done: string, warn: string, bad: string }}
 */
export function dictationPalette(accent, semantic) {
    const a = oklch(accent);
    const grey = a.C < TONE_C.grey;
    const C = grey ? GREY_TONE.C : Math.max(TONE_C.min, Math.min(TONE_C.max, a.C));
    const L = Math.max(TONE_L.min, Math.min(TONE_L.max, a.L));
    const done = hexOf(rgbOf(semantic.done)), warn = hexOf(rgbOf(semantic.warn)), bad = hexOf(rgbOf(semantic.bad));
    const away = [done, warn, bad].map(c => oklch(c).h);
    const hue = clearHue(grey ? GREY_TONE.h : a.h, away, SEMANTIC_GAP);
    const turn = hueGap(hue, COMMAND_POLE) < COMMAND_TURN / 2 ? -1 : hueToward(hue, COMMAND_POLE);
    const command = clearHue(hue + turn * COMMAND_TURN, away, SEMANTIC_GAP, turn);
    const tone = (/** @type {number} */ l, /** @type {number} */ c, /** @type {number} */ h) => {
        let k = l, out = oklchHex(k, c, h);
        while (contrastRatio(out, ISLAND_GROUND) < 4.5 && k < 0.98) out = oklchHex(k += 0.02, c, h);
        return out;
    };
    return {
        listening: tone(L, C, hue),
        writing: tone(Math.min(TONE_L.max + 0.02, L + 0.02), C * 0.95, command),
        private: oklchHex(0.8, 0.012, hue),
        done, warn, bad,
    };
}

/** @type {Record<string, number>} */
export const COMPANION_TURN = { listening: 30, writing: 30, command: -32, warn: 14, done: 18, failed: 12, private: 0 };

/** @param {string} kind @param {number} hue @returns {number} */
export function companionTurn(kind, hue) {
    return (COMPANION_TURN[kind] || 0) * hueToward(hue, COMMAND_POLE);
}

/** @param {Colour} base @param {string} kind @param {boolean} light @returns {{ tint: string, tint2: string, tint3: string }} */
export function edgeTints(base, kind, light) {
    const b = oklch(base);
    const turn = companionTurn(kind, b.h);
    if (kind === 'private') {
        const L = light ? 0.38 : 0.84;
        return { tint: oklchHex(L, 0.012, b.h), tint2: oklchHex(L + (light ? 0.04 : -0.04), 0.014, b.h), tint3: oklchHex(light ? 0.3 : 0.94, 0.008, b.h) };
    }
    const L = light ? Math.max(0.5, Math.min(0.6, b.L - 0.2)) : b.L;
    const C = light ? Math.min(0.2, b.C * 1.15) : b.C;
    return {
        tint: oklchHex(L, C, b.h),
        tint2: oklchHex(light ? L - 0.03 : Math.min(0.9, L + 0.02), C * 0.92, b.h + turn),
        tint3: light ? oklchHex(L - 0.08, Math.min(0.22, C * 1.2), b.h + turn / 2) : oklchHex(0.94, C * 0.4, b.h + turn / 2),
    };
}
