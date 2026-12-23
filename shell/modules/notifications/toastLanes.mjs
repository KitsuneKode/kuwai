// @ts-check

/**
 * @typedef {{ screen?: string, leaving?: boolean, flung?: boolean, reach?: number, cardHeight?: number }} Toast
 * @typedef {{ front: number, shown: number, collapsed: number, expanded: number }} LaneHeights
 */

/** @param {string} name @param {ReadonlyArray<string>} screens @returns {boolean} */
function present(name, screens) { return !!name && screens.indexOf(name) >= 0; }

/** @param {string} target @param {string} focused @param {ReadonlyArray<string>} screens @returns {string} */
export function placeOn(target, focused, screens) {
    if (present(target, screens)) return target;
    if (present(focused, screens)) return focused;
    return screens.length ? screens[0] : "";
}

/** @param {string | undefined} screen @param {string} focused @param {ReadonlyArray<string>} screens @returns {string} */
export function laneScreen(screen, focused, screens) {
    return screen ? placeOn(screen, focused, screens) : "";
}

/** @template {Toast} T @param {ReadonlyArray<T>} stack @returns {T[]} */
export function unplaced(stack) { return stack.filter(t => !t.screen); }

/** @template {Toast} T @param {ReadonlyArray<T>} stack @param {string} name @param {string} focused @param {ReadonlyArray<string>} screens @returns {T[]} */
export function laneOf(stack, name, focused, screens) {
    return stack.filter(t => !!name && laneScreen(t.screen, focused, screens) === name);
}

/** @template {Toast} T @param {ReadonlyArray<T>} stack @param {string} focused @param {ReadonlyArray<string>} screens @returns {string} */
export function keyScreen(stack, focused, screens) {
    const live = stack.filter(t => !t.leaving && !!t.screen);
    if (live.some(t => laneScreen(t.screen, focused, screens) === focused)) return focused;
    return live.length ? laneScreen(live[0].screen, focused, screens) : "";
}

/** @param {ReadonlyArray<Toast>} live @param {number} index @param {number} gap @returns {number} */
export function offsetOf(live, index, gap) {
    let o = 0;
    for (let k = 0; k < index && k < live.length; k++) o += (live[k].cardHeight || 0) + gap;
    return o;
}

/** @param {ReadonlyArray<Toast>} live @param {number} visible @param {number} gap @returns {LaneHeights} */
export function heights(live, visible, gap) {
    const shown = Math.min(live.length, visible);
    const front = live.length ? live[0].cardHeight || 0 : 0;
    const expanded = shown ? offsetOf(live, shown - 1, gap) + (live[shown - 1].cardHeight || 0) : 0;
    return { front: front, shown: shown, collapsed: front + gap * Math.max(0, shown - 1), expanded: expanded };
}

/** @template T @param {ReadonlyArray<T>} shown @param {ReadonlyArray<T>} asked @param {boolean} held @returns {T[]} */
export function arrange(shown, asked, held) {
    if (!held) return asked.slice();
    return shown.filter(t => asked.indexOf(t) >= 0).concat(asked.filter(t => shown.indexOf(t) < 0));
}

/** @param {ReadonlyArray<Toast>} stack @returns {number} */
export function flightReach(stack) {
    return stack.reduce((m, t) => t.flung ? Math.max(m, t.reach || 0) : m, 0);
}

/** @param {{ x: number, y: number, right: number, top: number, width: number, height: number }} p @returns {boolean} */
export function pointerOver(p) {
    return p.x >= p.right - p.width && p.x <= p.right && p.y >= p.top && p.y <= p.top + p.height;
}
