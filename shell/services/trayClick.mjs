// @ts-check

/**
 * @typedef {{ id?: string, title?: string, hasMenu?: boolean, onlyMenu?: boolean }} TrayItem
 * @typedef {{ app: boolean, moved: boolean, windowed: boolean }} Answer
 */

/** @param {TrayItem} item @returns {"menu" | "activate"} */
export function leftClick(item) {
    return item.onlyMenu && item.hasMenu ? "menu" : "activate";
}

/** @param {string | undefined} s */
function squash(s) { return String(s || "").toLowerCase().replace(/[^a-z0-9]+/g, ""); }

/** @param {TrayItem} item @param {ReadonlyArray<string>} classes @returns {boolean} */
export function ownsWindow(item, classes) {
    if ([squash(item.id), squash(item.title)].some(n => n === "steam" || n === "comvalvesoftwaresteam"))
        return classes.some(c => /^(steam|com\.valvesoftware\.steam)$/i.test(c));
    const names = [squash(item.id), squash(item.title)].filter(n => n.length >= 3);
    return classes.map(squash).filter(c => c.length >= 3).some(c => names.some(n => n.includes(c) || c.includes(n)));
}

/** @param {TrayItem} item @param {Answer} answer @returns {boolean} */
export function menuInstead(item, answer) {
    return !!item.hasMenu && !item.onlyMenu && answer.app && !answer.moved && !answer.windowed;
}
