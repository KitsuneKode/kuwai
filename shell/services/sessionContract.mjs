export const SESSION_CONTRACT_VERSION = 1;

export function buildSessionV1(input) {
    const o = input || {};
    return {
        v: SESSION_CONTRACT_VERSION,
        locked: !!o.locked,
        keyboard_panel: !!o.keyboardPanel,
        open_panel: String(o.openPanel || ""),
        theme: String(o.theme || ""),
        palette_path: String(o.palettePath || ""),
        updated_at_ms: Number.isFinite(o.updatedAtMs) && o.updatedAtMs >= 0 ? Math.floor(o.updatedAtMs) : 0
    };
}

export function parseSessionV1(raw) {
    if (typeof raw !== "string" || !raw.trim()) return { ok: false, reason: "empty", data: null };
    let doc;
    try {
        doc = JSON.parse(raw);
    } catch (e) {
        return { ok: false, reason: "invalid-json", data: null };
    }
    if (!doc || typeof doc !== "object" || Array.isArray(doc)) return { ok: false, reason: "not-object", data: null };
    if (doc.v !== SESSION_CONTRACT_VERSION) return { ok: false, reason: "unsupported-version", data: null };
    if (typeof doc.locked !== "boolean" || typeof doc.keyboard_panel !== "boolean") return { ok: false, reason: "bad-fields", data: null };
    if (typeof doc.theme !== "string" || typeof doc.palette_path !== "string") return { ok: false, reason: "bad-fields", data: null };
    return {
        ok: true,
        reason: "",
        data: {
            v: SESSION_CONTRACT_VERSION,
            locked: doc.locked,
            keyboard_panel: doc.keyboard_panel,
            open_panel: typeof doc.open_panel === "string" ? doc.open_panel : "",
            theme: doc.theme,
            palette_path: doc.palette_path,
            updated_at_ms: Number.isSafeInteger(doc.updated_at_ms) && doc.updated_at_ms >= 0 ? doc.updated_at_ms : 0
        }
    };
}
