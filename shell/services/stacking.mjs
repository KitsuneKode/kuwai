/** @typedef {"top" | "overlay"} Layer */

/** @param {Record<string, string>} drawn @param {string} who @param {string} screen @param {boolean} on @returns {Record<string, string>} */
export function drawnWith(drawn, who, screen, on) {
    const was = (drawn || {})[who] || "";
    const now = on && screen ? screen : was === screen ? "" : was;
    if (now === was) return drawn || {};
    const next = Object.assign({}, drawn || {});
    if (now) next[who] = now;
    else delete next[who];
    return next;
}

/** @param {Record<string, string>} drawn @param {string} screen @returns {boolean} */
export function drawnOn(drawn, screen) {
    return !!screen && Object.values(drawn || {}).includes(screen);
}

/** @param {boolean} film @returns {Layer} */
export function voxLayer(film) {
    return film ? "overlay" : "top";
}

/** @param {{ film: boolean, overFilm: boolean, vox: boolean, shelf: boolean }} s @returns {Layer} */
export function islandLayer(s) {
    if (s.overFilm) return "overlay";
    return !s.film && s.vox && !s.shelf ? "overlay" : "top";
}

/** @param {boolean} on @param {number} screenW @param {number} frameW @param {number} bottom @returns {{ x: number, y: number, w: number, h: number } | null} */
export function filmHole(on, screenW, frameW, bottom) {
    if (!on || !(frameW > 0) || !(bottom > 0) || !(screenW > 0)) return null;
    return { x: Math.round((screenW - frameW) / 2), y: 0, w: Math.round(frameW), h: Math.round(bottom) };
}

/** @param {{ x: number, y: number, w: number, h: number } | null | undefined} r @param {number} pad @returns {{ x: number, y: number, w: number, h: number } | null} */
export function padded(r, pad) {
    return r && r.w > 0 && r.h > 0 ? { x: r.x - pad, y: r.y - pad, w: r.w + pad * 2, h: r.h + pad * 2 } : null;
}

/** @param {{ panel: boolean, center: boolean }} s @returns {boolean} */
export function ringAside(s) {
    return !!(s.panel || s.center);
}
