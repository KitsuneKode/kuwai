import { readFileSync } from "node:fs";
import * as Appearance from "../../shell/config/appearance.mjs";
import * as DictationPalette from "../../shell/config/dictationPalette.mjs";
import * as AgentRegistry from "../../shell/config/agentRegistry.mjs";

export const source = readFileSync(new URL("../../shell/config/Theme.qml", import.meta.url), "utf8");
const make = (r, g, b, a = 1) => {
    const max = Math.max(r, g, b), min = Math.min(r, g, b), d = max - min, l = (max + min) / 2;
    const h = d === 0 ? -1 : (max === r ? ((g - b) / d + 6) % 6 : max === g ? (b - r) / d + 2 : (r - g) / d + 4) / 6;
    return { r, g, b, a, hslHue: h, hslLightness: l, hslSaturation: d === 0 ? 0 : d / (1 - Math.abs(2 * l - 1)) };
};
export const colour = c => {
    if (typeof c !== "string") return c;
    const n = c.slice(1);
    const at = n.length === 8 ? 2 : 0;
    return make(...[0, 2, 4].map(i => parseInt(n.slice(at + i, at + i + 2), 16) / 255), at ? parseInt(n.slice(0, 2), 16) / 255 : 1);
};
const hsla = (h, s, l, a) => {
    const k = n => (n + h * 12) % 12, m = s * Math.min(l, 1 - l);
    const f = n => l - m * Math.max(-1, Math.min(k(n) - 3, 9 - k(n), 1));
    return make(f(0), f(8), f(4), a);
};
export const Qt = {
    color: colour, hsla,
    rgba: (r, g, b, a) => make(r, g, b, a),
    alpha: (c, a) => { const k = colour(c); return make(k.r, k.g, k.b, a * k.a); },
    tint: (a, b) => over(b, a),
    colorEqual: (a, b) => { const x = colour(a), y = colour(b); return ["r", "g", "b", "a"].every(k => Math.abs(x[k] - y[k]) < 1e-4); },
};
export function over(top, ground) {
    const t = colour(top), g = colour(ground);
    const a = t.a + g.a * (1 - t.a);
    if (a === 0) return make(0, 0, 0, 0);
    const mix = k => (t[k] * t.a + g[k] * g.a * (1 - t.a)) / a;
    return make(mix("r"), mix("g"), mix("b"), a);
}
const lin = v => (v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4));
const lum = c => 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
export function ratio(ink, ground) {
    const g = colour(ground), i = over(ink, g);
    const a = lum(i), b = lum(g);
    return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
}

function block(at) {
    let depth = 0;
    for (let i = source.indexOf("{", at); i < source.length; i++) {
        if (source[i] === "{") depth++;
        else if (source[i] === "}" && --depth === 0) return source.slice(source.indexOf("{", at), i + 1);
    }
    return "";
}
const declared = new Map();
for (const m of source.matchAll(/^ {4}(?:readonly )?property (color|real|int|bool|var|string) (\w+): (.*)$/gm)) {
    let body = m[3];
    if (body.trim() === "{") body = "(() => " + block(m.index + m[0].length - 1) + ")()";
    else if (/[(,?:|&]$/.test(body) || (body.match(/[([{]/g) || []).length > (body.match(/[)\]}]/g) || []).length) {
        let rest = source.slice(m.index + m[0].length), n = 0;
        while (n < 12 && (body.match(/[([{]/g) || []).length > (body.match(/[)\]}]/g) || []).length) {
            const end = rest.indexOf("\n", 1);
            body += rest.slice(0, end); rest = rest.slice(end); n++;
        }
    }
    declared.set(m[2], { type: m[1], body });
}
const methods = new Map();
for (const m of source.matchAll(/^ {4}function (\w+)\(([^)]*)\) \{/gm)) methods.set(m[1], `(function ${m[1]}(${m[2]}) ${block(m.index + m[0].length - 1)})`);

export const colourRoles = [...declared].filter(([, d]) => d.type === "color").map(([name]) => name);

export function theme(set = {}, settings = {}) {
    const values = new Map(Object.entries({ Appearance, DictationPalette, AgentRegistry, Qt, Quickshell: { env: () => "" }, Paths: { stateHome: "" },
        Settings: { highContrast: false, reduceTransparency: false, textScale: 1, appearance: "dark", ...settings }, inGreeter: false, covered: false, daylight: false, ...set }));
    const scope = new Proxy({}, {
        has: (_, k) => typeof k === "string" && (values.has(k) || declared.has(k) || methods.has(k) || k === "root"),
        get: (_, k) => {
            if (k === Symbol.unscopables) return undefined;
            if (k === "root") return scope;
            if (!values.has(k)) {
                const d = declared.get(k);
                const run = new Function("T", `with (T) { return (${d ? d.body : methods.get(k)}); }`)(scope);
                values.set(k, d && d.type === "color" ? colour(run) : run);
            }
            return values.get(k);
        },
    });
    return scope;
}
export const dark = (settings = {}) => theme({ day: 0 }, settings);
export const light = (settings = {}) => theme({ day: 1 }, { appearance: "light", ...settings });
