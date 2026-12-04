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
