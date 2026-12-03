/** @typedef {"away" | "everywhere" | "reach"} RecordControls */
/** @typedef {"none" | "dot" | "satellite"} RecordShow */

/** @param {string[]} screens @param {string[]} named @param {string} target @returns {string[]} */
export function recordedScreens(screens, named, target) {
    const list = Array.isArray(screens) ? screens.filter(s => !!s) : [];
    const listed = (Array.isArray(named) ? named : []).filter(n => list.indexOf(n) >= 0);
    if (listed.length) return listed;
    if (target && list.indexOf(target) >= 0) return [target];
    return list.slice();
}

/** @param {{ recording: boolean, here: boolean, anyFree: boolean, controls: string, reach: boolean, bare: boolean, away: boolean, follow?: boolean }} o
 * @returns {RecordShow} */
export function recordShow(o) {
    if (!o || !o.recording || o.away) return "none";
    const controls = o.controls === "everywhere" || o.controls === "reach" ? o.controls : "away";
    const satellite = controls === "everywhere" ? true
        : controls === "reach" ? !!o.reach
        : !o.here || ((!o.anyFree || !!o.follow) && !!o.reach);
    if (satellite) return "satellite";
    return o.bare ? "none" : "dot";
}

/** @param {string[]} before @param {string[]} after @returns {boolean} */
export function switchedScreens(before, after) {
    const a = (before || []).slice().sort().join(","), b = (after || []).slice().sort().join(",");
    return a !== "" && b !== "" && a !== b;
}
