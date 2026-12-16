// @ts-check

export const REASONS = Object.freeze([
    "press",
    "key",
    "drag",
    "wheel",
    "typeahead",
    "select",
    "escape",
    "outside",
    "program",
]);

export const SOURCES = Object.freeze([
    "person",
    "agent",
    "ipc",
]);

/**
 * @typedef {"press" | "key" | "drag" | "wheel" | "typeahead" | "select" | "escape" | "outside" | "program"} ChangeReason
 * @typedef {"person" | "agent" | "ipc"} ChangeSource
 * @typedef {{ reason: ChangeReason, source: ChangeSource, cancelled: boolean, cancel: () => void }} ChangeDetails
 */

/** @param {any} reason @returns {boolean} */
export function isReason(reason) {
    return typeof reason === "string" && REASONS.indexOf(reason) >= 0;
}

/** @param {any} source @returns {boolean} */
export function isSource(source) {
    return typeof source === "string" && SOURCES.indexOf(source) >= 0;
}

/**
 * @param {string} [reason]
 * @param {string} [source]
 * @returns {ChangeDetails}
 */
export function details(reason, source) {
    const r = /** @type {ChangeReason} */ (isReason(reason) ? reason : "program");
    const s = /** @type {ChangeSource} */ (isSource(source) ? source : "person");
    const d = {
        reason: r,
        source: s,
        cancelled: false,
        cancel() {
            d.cancelled = true;
        },
    };
    return d;
}

/**
 * @param {any} value
 * @param {string} [reason]
 * @param {string} [source]
 * @param {((value: any, details: ChangeDetails) => void) | null} [notify]
 * @param {((value: any, details: ChangeDetails) => void) | null} [commit]
 * @returns {boolean}
 */
export function request(value, reason, source, notify, commit) {
    const d = details(reason, source);
    if (typeof notify === "function") notify(value, d);
    if (d.cancelled) return false;
    if (typeof commit === "function") commit(value, d);
    return true;
}
