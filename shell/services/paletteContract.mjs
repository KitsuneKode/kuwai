export const PALETTE_CONTRACT_VERSION = 1;

/**
 * @param {unknown} v
 * @param {string} fallback
 */
function str(v, fallback) {
    const s = v == null ? "" : String(v).trim();
    return s || fallback;
}

/**
 * @param {unknown} v
 * @param {number} fallback
 */
function num(v, fallback) {
    const n = Number(v);
    return Number.isFinite(n) && n >= 0 ? n : fallback;
}

/**
 * @param {Record<string, any> | null | undefined} input
 */
export function buildPaletteV1(input) {
    const o = input || {};
    const c = o.colors || {};
    const r = o.radii || {};
    const s = o.spacing || {};
    const f = o.fonts || {};
    return {
        v: PALETTE_CONTRACT_VERSION,
        theme: str(o.theme, ""),
        mode: o.mode === "light" ? "light" : "dark",
        high_contrast: !!o.highContrast,
        reduce_motion: !!o.reduceMotion,
        text_scale: Math.max(1, Math.min(2, num(o.textScale, 1))),
        colors: {
            accent: str(c.accent, "#0a84ff"),
            accent_text: str(c.accentText, "#5ac8fa"),
            on_accent: str(c.onAccent, "#ffffff"),
            bg: str(c.bg, "#16161d"),
            fg: str(c.fg, "#ffffff"),
            surface: str(c.surface, "#111114"),
            surface_solid: str(c.surfaceSolid, "#1c1c1f"),
            red: str(c.red, "#ff453a"),
            orange: str(c.orange, "#ff9f0a"),
            green: str(c.green, "#30d158"),
            blue: str(c.blue, "#0a84ff"),
            pink: str(c.pink, "#ff375f")
        },
        radii: {
            r1: Math.round(num(r.r1, 8)),
            r2: Math.round(num(r.r2, 12)),
            r3: Math.round(num(r.r3, 16)),
            r4: Math.round(num(r.r4, 22))
        },
        spacing: {
            s1: Math.round(num(s.s1, 4)),
            s2: Math.round(num(s.s2, 8)),
            s3: Math.round(num(s.s3, 12)),
            s4: Math.round(num(s.s4, 16)),
            s5: Math.round(num(s.s5, 24))
        },
        fonts: {
            sans: str(f.sans, "Geist"),
            mono: str(f.mono, "Geist Mono")
        },
        updated_at_ms: Number.isFinite(o.updatedAtMs) && o.updatedAtMs >= 0 ? Math.floor(o.updatedAtMs) : 0
    };
}

/**
 * @param {unknown} raw
 */
export function parsePaletteV1(raw) {
    if (typeof raw !== "string" || !raw.trim()) return { ok: false, reason: "empty", data: null };
    let doc;
    try {
        doc = JSON.parse(raw);
    } catch (e) {
        return { ok: false, reason: "invalid-json", data: null };
    }
    if (!doc || typeof doc !== "object" || Array.isArray(doc)) return { ok: false, reason: "not-object", data: null };
    if (doc.v !== PALETTE_CONTRACT_VERSION) return { ok: false, reason: "unsupported-version", data: null };
    if (typeof doc.theme !== "string" || (doc.mode !== "dark" && doc.mode !== "light")) return { ok: false, reason: "bad-fields", data: null };
    if (!doc.colors || typeof doc.colors !== "object" || typeof doc.colors.accent !== "string" || typeof doc.colors.bg !== "string") {
        return { ok: false, reason: "bad-fields", data: null };
    }
    if (!doc.radii || typeof doc.radii !== "object" || !doc.spacing || typeof doc.spacing !== "object" || !doc.fonts || typeof doc.fonts !== "object") {
        return { ok: false, reason: "bad-fields", data: null };
    }
    return {
        ok: true,
        reason: "",
        data: buildPaletteV1({
            theme: doc.theme,
            mode: doc.mode,
            highContrast: doc.high_contrast,
            reduceMotion: doc.reduce_motion,
            textScale: doc.text_scale,
            colors: {
                accent: doc.colors.accent,
                accentText: doc.colors.accent_text,
                onAccent: doc.colors.on_accent,
                bg: doc.colors.bg,
                fg: doc.colors.fg,
                surface: doc.colors.surface,
                surfaceSolid: doc.colors.surface_solid,
                red: doc.colors.red,
                orange: doc.colors.orange,
                green: doc.colors.green,
                blue: doc.colors.blue,
                pink: doc.colors.pink
            },
            radii: doc.radii,
            spacing: doc.spacing,
            fonts: doc.fonts,
            updatedAtMs: doc.updated_at_ms
        })
    };
}
