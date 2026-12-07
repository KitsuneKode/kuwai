// @ts-check

export const STATUS = Object.freeze({ Null: 0, Ready: 1, Loading: 2, Error: 3 });

/**
 * @typedef {{ thumb?: string, path?: string, pending?: boolean, status?: number, fullTried?: boolean }} MediaInput
 */

/** @param {MediaInput} m @returns {string} */
export function file(m) {
    const thumb = String(m.thumb || ""), path = String(m.path || "");
    return !m.fullTried && thumb ? thumb : path;
}

/** @param {MediaInput} m @returns {boolean} */
export function canFallBack(m) {
    const thumb = String(m.thumb || ""), path = String(m.path || "");
    return !m.fullTried && !!thumb && !!path && path !== thumb;
}

/** @param {MediaInput} m @returns {"loading" | "ready" | "retry" | "failed"} */
export function phase(m) {
    if (m.pending) return "loading";
    if (!file(m)) return "failed";
    if (m.status === STATUS.Ready) return "ready";
    if (m.status === STATUS.Error) return canFallBack(m) ? "retry" : "failed";
    return "loading";
}
