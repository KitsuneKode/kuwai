/**
 * @typedef {{ id?: number, hasFullscreen?: boolean }} FilmWorkspace
 * @typedef {{
 *   workspace?: { id?: number } | null,
 *   lastIpcObject?: { fullscreen?: number | string | null, workspace?: { id?: number } | null } | null,
 *   wayland?: { fullscreen?: boolean } | null
 * }} FilmToplevel
 */

/** @param {FilmToplevel | null | undefined} t @returns {number | undefined} */
function workspaceOf(t) {
    if (!t) return undefined;
    if (t.workspace && typeof t.workspace.id === "number") return t.workspace.id;
    const o = t.lastIpcObject;
    return o && o.workspace && typeof o.workspace.id === "number" ? o.workspace.id : undefined;
}

/** @param {FilmToplevel} t @returns {number | null} */
function modeOf(t) {
    const o = t.lastIpcObject;
    if (!o || o.fullscreen === undefined || o.fullscreen === null || o.fullscreen === "") return null;
    const n = Number(o.fullscreen);
    return Number.isFinite(n) ? n : null;
}

/** @param {FilmWorkspace | null | undefined} ws @param {ArrayLike<FilmToplevel | null | undefined> | null | undefined} toplevels @returns {boolean} */
export function workspaceHasTrueFullscreen(ws, toplevels) {
    if (!ws || !ws.hasFullscreen) return false;
    const all = toplevels ? Array.from(toplevels) : [];
    const here = all.filter(t => !!t && workspaceOf(t) === ws.id);
    let known = false;
    for (const t of here) {
        if (!t) continue;
        if (t.wayland && t.wayland.fullscreen) return true;
        const mode = modeOf(t);
        if (mode !== null && mode >= 2) return true;
        if (mode !== null || (t.wayland && t.wayland.fullscreen === false)) known = true;
    }
    return !known;
}

/** @param {{ fullscreen: boolean, wants: boolean, folding: boolean }} s @returns {boolean} */
export function overFilm(s) {
    return !!s.fullscreen && (!!s.wants || !!s.folding);
}

/** @param {{ typing: boolean, pinned: boolean, ranksOk: boolean[] }} s @returns {boolean} */
export function toastsAllowedOverFilm(s) {
    return !!s.typing || !!s.pinned || (Array.isArray(s.ranksOk) && s.ranksOk.some(Boolean));
}

/** @param {{ film: boolean, allowed: boolean }} s @returns {boolean} */
export function toastsShown(s) {
    return !s.film || !!s.allowed;
}

/** @param {{ shown: boolean, wants: boolean }} s @returns {boolean} */
export function toastsTakeKeys(s) {
    return !!s.shown && !!s.wants;
}

/** @param {{ showBar: boolean, film: boolean, overFilm: boolean, peeking: boolean, away: boolean }} s @returns {boolean} */
export function edgeArmed(s) {
    return !!s.showBar && !!s.film && !s.away && (!s.overFilm || !!s.peeking);
}

/** @param {{ peeking: boolean, holding: boolean }} s @returns {"keep" | "wait" | "idle"} */
export function edgeLeave(s) {
    if (!s.peeking) return "idle";
    return s.holding ? "keep" : "wait";
}

/** @param {number} restW @returns {number} */
export function edgeWidth(restW) {
    return Math.round(Math.min(320, Math.max(0, Number(restW) || 0) + 40));
}
