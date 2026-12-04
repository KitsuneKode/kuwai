/** @typedef {{ panel: string, screen: string, keyless: boolean }} Shown */

/** @param {Shown} shown @param {string} screen @returns {boolean} */
export function heldFrom(shown, screen) {
    return !!shown.panel && (shown.screen === screen || !shown.keyless);
}

/** @param {Shown} shown @param {string} name @param {string} screen @returns {boolean} */
export function closes(shown, name, screen) {
    return shown.panel === name && heldFrom(shown, screen);
}
