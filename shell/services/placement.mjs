/** @param {string} name @param {ReadonlyArray<string>} screens @returns {boolean} */
function present(name, screens) { return !!name && screens.indexOf(name) >= 0; }

/** @param {string} target @param {string} focused @param {ReadonlyArray<string>} screens @returns {string} */
export function placeOn(target, focused, screens) {
    if (present(target, screens)) return target;
    if (present(focused, screens)) return focused;
    return screens.length ? screens[0] : "";
}
