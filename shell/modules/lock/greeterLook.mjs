// @ts-check

export const LOOKS = ["breath", "caustic"];

/**
 * The login screen's look: breath unless caustic is asked for by name.
 * @param {unknown} want
 * @returns {string}
 */
export function look(want) {
    const name = String(want || "").trim().toLowerCase();
    return LOOKS.indexOf(name) >= 0 ? name : "breath";
}

/**
 * Where a picture decoded to cover w×h sits in its texture, as awww and
 * Image.PreserveAspectCrop place it (centred): x, y, width, height in 0..1.
 * @param {number} iw @param {number} ih @param {number} w @param {number} h
 * @returns {{ x: number, y: number, z: number, w: number }}
 */
export function coverCrop(iw, ih, w, h) {
    if (!iw || !ih || !w || !h) return { x: 0, y: 0, z: 1, w: 1 };
    const ia = iw / ih, sa = w / h;
    if (ia > sa) { const k = sa / ia; return { x: (1 - k) / 2, y: 0, z: k, w: 1 }; }
    const k = ia / sa;
    return { x: 0, y: (1 - k) / 2, z: 1, w: k };
}

/**
 * The ripple slot a keystroke takes: the next of four, round.
 * @param {number} slot
 * @returns {number}
 */
export function nextSlot(slot) {
    return ((Math.floor(Number(slot) || 0) % 4) + 5) % 4;
}

/**
 * The frost on the glass: light and uneven at rest, full while asking.
 * @param {number} rest @param {number} f
 * @returns {number}
 */
export function frost(rest, f) {
    const k = Math.max(0, Math.min(1, f));
    return rest + (1 - rest) * k;
}
