// @ts-check

/**
 * @typedef {{ layout?: unknown, active_keymap?: unknown, capsLock?: unknown, main?: unknown }} Keyboard
 * @typedef {{ checking?: boolean, note?: string, error?: string, caps?: boolean, layout?: string, finger?: boolean, fingerSaid?: string }} PillState
 */

/** @param {Keyboard} k @returns {boolean} */
function several(k) {
    return String(k.layout || "").split(",").filter(s => s.trim() !== "").length > 1;
}

/**
 * @param {{ keyboards?: unknown } | null | undefined} devices
 * @returns {{ caps: boolean, layout: string }}
 */
export function keyboardCue(devices) {
    const list = devices && Array.isArray(devices.keyboards) ? devices.keyboards : [];
    /** @type {Keyboard[]} */
    const all = list.filter(k => k && typeof k === "object");
    const main = all.find(k => k.main === true);
    const pick = main ? (several(main) ? main : null) : all.find(several) || null;
    const name = pick ? String(pick.active_keymap || "").replace(/\s+/g, " ").trim() : "";
    return { caps: all.some(k => k.capsLock === true), layout: name.length > 40 ? name.slice(0, 39) + "…" : name };
}

/** @param {PillState} s @returns {string} */
export function pillLine(s) {
    if (s.checking) return s.note || "Checking…";
    if (s.error) return s.error;
    if (s.caps) return s.layout ? "Caps Lock on · " + s.layout : "Caps Lock on";
    if (s.fingerSaid) return s.fingerSaid;
    if (s.layout) return s.finger ? s.layout + " · or touch the sensor" : s.layout;
    return s.finger ? "Or touch the sensor" : " ";
}

/** @param {PillState} s @returns {string} */
export function hintLine(s) {
    if (s.fingerSaid) return s.fingerSaid;
    return s.finger ? "Touch the sensor or press any key" : "Press any key to unlock";
}
