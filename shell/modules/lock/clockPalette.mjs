// @ts-check

/**
 * @typedef {{ r: number, g: number, b: number }} Rgb
 * @typedef {{ L: number, C: number, h: number }} Lch
 * @typedef {"auto" | "theme" | "crisp"} ClockMode
 * @typedef {{ mode?: string, accent?: Rgb | null, mood?: Rgb | null, bright?: number, dim?: number, base?: number, most?: number, want?: number, rich?: boolean }} InkAsk
 * @typedef {{ r: number, g: number, b: number, dark: boolean, contrast: number, shade: number, mode: ClockMode }} Ink
 * @typedef {{ bright: number, dim: number, mood: Rgb }} ZoneStats
 * @typedef {{ hue: number, chroma: number, L: number }} Voice
 */

export const TARGET = 4.5;
export const MOST = 0.62;
export const BASE = 0.22;
/** @type {ReadonlyArray<ClockMode>} */
export const MODES = Object.freeze(["auto", "theme", "crisp"]);

const WARM_HUE = 85;
const INK_HUE = 265;
const SHADE_STEP = 0.02;

/** @param {number} v @returns {number} */
function clamp01(v) { return Math.max(0, Math.min(1, Number(v) || 0)); }

/** @param {number} v @returns {number} */
export function toLinear(v) { return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); }

/** @param {number} v @returns {number} */
export function fromLinear(v) { return v <= 0.0031308 ? 12.92 * v : 1.055 * Math.pow(v, 1 / 2.4) - 0.055; }

/** @param {Rgb} c @returns {number} */
export function luminance(c) {
    return 0.2126 * toLinear(clamp01(c.r)) + 0.7152 * toLinear(clamp01(c.g)) + 0.0722 * toLinear(clamp01(c.b));
}

/** @param {number} la @param {number} lb @returns {number} */
export function ratio(la, lb) { return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05); }

/** @param {Rgb} a @param {Rgb} b @returns {number} */
export function contrast(a, b) { return ratio(luminance(a), luminance(b)); }

/** @param {number} v @returns {number} */
export function greyLum(v) { return toLinear(clamp01(v)); }

/** @param {Rgb} c @returns {Lch} */
export function toOklch(c) {
    const r = toLinear(clamp01(c.r)), g = toLinear(clamp01(c.g)), b = toLinear(clamp01(c.b));
    const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    const L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s;
    const A = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
    const B = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
    const h = Math.atan2(B, A) * 180 / Math.PI;
    return { L: L, C: Math.sqrt(A * A + B * B), h: h < 0 ? h + 360 : h };
}

/** @param {Lch} c @returns {Rgb & { inGamut: boolean }} */
function rawRgb(c) {
    const A = c.C * Math.cos(c.h * Math.PI / 180), B = c.C * Math.sin(c.h * Math.PI / 180);
    const l = Math.pow(c.L + 0.3963377774 * A + 0.2158037573 * B, 3);
    const m = Math.pow(c.L - 0.1055613458 * A - 0.0638541728 * B, 3);
    const s = Math.pow(c.L - 0.0894841775 * A - 1.2914855480 * B, 3);
    const lin = [
        4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
        -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
        -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
    ];
    const inGamut = lin.every(v => v >= -1e-4 && v <= 1 + 1e-4);
    const [r, g, b] = lin.map(v => clamp01(fromLinear(Math.max(0, v))));
    return { r: r, g: g, b: b, inGamut: inGamut };
}

/** @param {Lch} c @returns {Rgb} */
export function fromOklch(c) {
    let chroma = Math.max(0, c.C);
    const L = clamp01(c.L);
    for (let i = 0; i < 24; i++) {
        const out = rawRgb({ L: L, C: chroma, h: c.h });
        if (out.inGamut || chroma < 1e-4) return { r: out.r, g: out.g, b: out.b };
        chroma *= 0.85;
    }
    const grey = rawRgb({ L: L, C: 0, h: 0 });
    return { r: grey.r, g: grey.g, b: grey.b };
}

/**
 * @param {number} inkLum @param {number} bright @param {number} base @param {number} most @param {number} want
 * @returns {number}
 */
export function shadeFor(inkLum, bright, base, most, want) {
    const b0 = clamp01(base), top = Math.max(b0, clamp01(most));
    for (let s = b0; s <= top + 0.001; s += SHADE_STEP) {
        if (ratio(inkLum, greyLum(clamp01(bright) * (1 - s))) >= want) return Math.max(0, 1 - (1 - s) / (1 - b0));
    }
    return b0 >= 1 ? 0 : 1 - (1 - top) / (1 - b0);
}

/** @param {ReadonlyArray<number>} pixels @returns {ZoneStats} */
export function zoneStats(pixels) {
    const tops = [], lums = [];
    let r = 0, g = 0, b = 0;
    for (let i = 0; i + 3 < pixels.length; i += 4) {
        const c = { r: pixels[i] / 255, g: pixels[i + 1] / 255, b: pixels[i + 2] / 255 };
        tops.push(Math.max(c.r, c.g, c.b));
        lums.push(luminance(c));
        r += c.r; g += c.g; b += c.b;
    }
    const n = tops.length;
    if (!n) return { bright: 0, dim: 0, mood: { r: 0, g: 0, b: 0 } };
    tops.sort((x, y) => x - y);
    lums.sort((x, y) => x - y);
    return {
        bright: tops[Math.min(n - 1, Math.floor(n * 0.95))],
        dim: fromLinear(lums[Math.min(n - 1, Math.floor(n * 0.05))]),
        mood: { r: r / n, g: g / n, b: b / n }
    };
}

/** @param {unknown} mode @returns {ClockMode} */
export function modeOf(mode) {
    return MODES.indexOf(/** @type {ClockMode} */ (mode)) >= 0 ? /** @type {ClockMode} */ (mode) : "auto";
}

/** @param {ClockMode} mode @param {Lch} accent @param {Lch | null} mood @param {boolean} dark @param {boolean} [rich] @returns {Voice} */
export function voiceOf(mode, accent, mood, dark, rich) {
    if (mode === "crisp") return dark ? { hue: INK_HUE, chroma: 0.012, L: 0.22 } : { hue: WARM_HUE, chroma: 0.012, L: 0.975 };
    if (mode === "theme") {
        const c = Math.min(accent.C, dark ? 0.1 : 0.075);
        return dark ? { hue: accent.h, chroma: c, L: 0.34 } : { hue: accent.h, chroma: c, L: 0.92 };
    }
    const fromMood = !!mood && mood.C >= 0.025;
    const hue = fromMood && mood ? mood.h : accent.h;
    const source = Math.max(fromMood && mood ? mood.C : 0, accent.C);
    const c = Math.min(source * (rich ? 0.9 : 0.6), rich ? 0.1 : dark ? 0.055 : 0.04);
    return dark ? { hue: hue, chroma: c, L: 0.3 } : { hue: hue, chroma: c, L: rich ? 0.92 : 0.95 };
}

/** @param {Voice} v @param {number} L @returns {Rgb} */
function paint(v, L) {
    const fade = L > v.L ? (1 - L) / Math.max(1e-6, 1 - v.L) : L / Math.max(1e-6, v.L);
    return fromOklch({ L: L, C: v.chroma * Math.max(0, Math.min(1, fade)), h: v.hue });
}

/**
 * @param {Voice} v @param {number} bright @param {number} base @param {number} most @param {number} want
 * @returns {{ ink: Rgb, contrast: number, shade: number }}
 */
function lightInk(v, bright, base, most, want) {
    const judge = (/** @type {number} */ L) => {
        const ink = paint(v, L), lum = luminance(ink);
        const shade = shadeFor(lum, bright, base, most, want);
        const bg = greyLum(bright * (1 - base) * (1 - shade));
        return { ink: ink, contrast: ratio(lum, bg), shade: shade };
    };
    let best = judge(v.L);
    if (best.contrast >= want) return best;
    let lo = v.L, hi = 1;
    const top = judge(1);
    if (top.contrast < want) return top;
    best = top;
    for (let i = 0; i < 18; i++) {
        const mid = (lo + hi) / 2, got = judge(mid);
        if (got.contrast >= want) { best = got; hi = mid; } else lo = mid;
    }
    return best;
}

/**
 * @param {Voice} v @param {number} dim @param {number} base @param {number} want
 * @returns {{ ink: Rgb, contrast: number, shade: number }}
 */
function darkInk(v, dim, base, want) {
    const bg = greyLum(dim * (1 - base));
    const judge = (/** @type {number} */ L) => {
        const ink = paint(v, L);
        return { ink: ink, contrast: ratio(luminance(ink), bg), shade: 0 };
    };
    let best = judge(v.L);
    if (best.contrast >= want) return best;
    const floor = judge(0);
    if (floor.contrast < want) return floor;
    best = floor;
    let lo = 0, hi = v.L;
    for (let i = 0; i < 18; i++) {
        const mid = (lo + hi) / 2, got = judge(mid);
        if (got.contrast >= want) { best = got; lo = mid; } else hi = mid;
    }
    return best;
}

/** @param {number} dim @param {number} bright @param {number} base @param {number} want @returns {boolean} */
export function wantsDark(dim, bright, base, want) {
    const whiteAlone = ratio(1, greyLum(clamp01(bright) * (1 - base)));
    const blackAgainstDim = ratio(0, greyLum(clamp01(dim) * (1 - base)));
    return whiteAlone < want && blackAgainstDim >= want + 0.5;
}

/** @param {InkAsk} ask @returns {Ink} */
export function clockInk(ask) {
    const a = ask || {};
    const mode = modeOf(a.mode);
    const want = Math.max(TARGET, Number(a.want) || TARGET);
    const base = a.base === undefined ? BASE : clamp01(a.base);
    const most = a.most === undefined ? MOST : clamp01(a.most);
    const bright = clamp01(a.bright || 0), dim = Math.min(clamp01(a.dim || 0), bright || clamp01(a.dim || 0));
    const accent = toOklch(a.accent || { r: 0.04, g: 0.52, b: 1 });
    const mood = a.mood ? toOklch(a.mood) : null;
    const dark = wantsDark(dim, bright, base, want);
    const rich = a.rich === true;
    const voice = voiceOf(mode, accent, mood, dark, rich);
    let got = dark ? darkInk(voice, dim, base, want) : lightInk(voice, bright, base, most, want);
    if (got.contrast < want) {
        const other = dark ? lightInk(voiceOf(mode, accent, mood, false, rich), bright, base, most, want) : darkInk(voiceOf(mode, accent, mood, true, rich), dim, base, want);
        if (other.contrast > got.contrast) return Object.assign({}, other.ink, { dark: !dark, contrast: other.contrast, shade: other.shade, mode: mode });
    }
    return Object.assign({}, got.ink, { dark: dark, contrast: got.contrast, shade: got.shade, mode: mode });
}
