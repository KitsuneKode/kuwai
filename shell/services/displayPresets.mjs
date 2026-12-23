// @ts-check

/**
 * @typedef {{ id: string, label: string, about: string }} Preset
 * @typedef {{ name?: string, description?: string, profile?: boolean, profileSelected?: boolean, profileUse?: string, hdr?: boolean }} Screen
 */

/** @type {Preset[]} */
export const PRESETS = [
    { id: "everyday", label: "Everyday", about: "Each screen at its configured refresh rate" },
    { id: "accurate", label: "Accurate", about: "Night Shift, Dim and HDR are paused for color work" },
    { id: "design", label: "Design", about: "For web design, preview and export in sRGB" },
    { id: "photo", label: "Photo", about: "For photos, use an editor that reads embedded color profiles" },
    { id: "video", label: "Video", about: "Match playback rates for SDR editing · check the project color space" },
    { id: "movie", label: "Movie", about: "Match the refresh rate to 24, 30 and 60 fps where possible" },
    { id: "gaming", label: "Game", about: "Game look: no blur, shadows or animation · tearing allowed" },
    { id: "battery", label: "Battery", about: "Built-in screen at 60 Hz" },
];

export const CREATOR = ["accurate", "design", "photo", "video"];

export const TOP = ["everyday", "accurate", "movie", "gaming", "battery"];

/** @param {unknown} id @returns {boolean} */
export function isCreator(id) {
    return CREATOR.includes(String(id));
}

/** @param {unknown} id @returns {boolean} */
export function holdsLight(id) {
    return isCreator(id);
}

/** @param {unknown} id @returns {Preset} */
export function info(id) {
    return PRESETS.find(p => p.id === id) || PRESETS[0];
}

/** @returns {{ id: string, label: string }[]} */
export function topOptions(hasPanel = true) {
    return TOP.filter(id => id !== "battery" || hasPanel).map(id => ({ id, label: info(id).label }));
}

/** @returns {{ id: string, label: string }[]} */
export function creatorOptions() {
    return CREATOR.map(id => ({ id, label: id === "accurate" ? "General" : id === "video" ? "SDR video" : info(id).label }));
}

/** @param {unknown} id @returns {string} */
export function topOf(id) {
    return isCreator(id) ? "accurate" : info(id).id;
}

/** @param {string} picked @param {string} current @returns {string} */
export function pickTop(picked, current) {
    if (picked === "accurate" && isCreator(current)) return current;
    return info(picked).id;
}

/** @param {Screen} s @returns {string} */
export function screenLabel(s) {
    const name = String(s.name || "");
    if (/^(eDP|LVDS|DSI)-/.test(name)) return "Built-in";
    return String(s.description || "").replace(/\s+(0x)?[0-9A-Fa-f]{4,}$/, "") || name;
}

/** @param {Screen[]} list @returns {string} */
function names(list) {
    return list.map(screenLabel).join(", ");
}

/** @param {unknown} screens @param {string} preset @returns {string} */
export function profileNote(screens, preset) {
    const list = (Array.isArray(screens) ? screens : []).filter(s => s && s.name);
    if (!list.length) return "";
    const selected = list.filter(s => s.profileSelected);
    if (!isCreator(preset)) return selected.length ? "ICC profile selected for " + names(selected) : "";
    const found = list.filter(s => s.profile);
    const none = list.filter(s => !s.profile);
    if (!found.length) return "No ICC profile yet · colors follow each screen's own settings";
    const on = "ICC profile available for " + names(found);
    return none.length ? on + " · none on " + names(none) : on;
}

/** @param {Screen} s @param {string} preset @returns {string} */
export function profileDetail(s, preset) {
    if (!s || !s.profile) return "None yet · colors follow the screen's own settings";
    if (s.profileSelected) return "ICC profile selected";
    if (s.hdr) return "ICC profile off while HDR is on";
    if (s.profileUse === "always" && preset === "gaming") return "ICC profile off in Game";
    return "ICC profile for Accurate presets";
}

/**
 * @param {string | undefined} support
 * @param {{ hdr?: boolean, eotf?: string } | null | undefined} wire
 * @param {boolean} requested
 * @param {boolean} held
 */
export function hdrDetail(support, wire, requested, held) {
    if (wire?.hdr === true) return "HDR on · " + wire.eotf;
    if (support === "unsupported") return "HDR unavailable · no HDR metadata";
    if (support === "disabled") return "HDR disabled for this screen";
    if (held) return "HDR paused for color work";
    if (requested) return wire?.hdr === false ? "HDR requested · still sending SDR" : "HDR requested · signal unknown";
    if (support === "unknown" || !support) return "HDR support unknown";
    const source = support === "configured" ? "configured" : "supported";
    return wire?.hdr === false ? "HDR off · " + source : "HDR " + source + " · signal unknown";
}
