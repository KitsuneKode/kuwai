// @ts-check

/** @param {number} d @param {number} dim */
export function rubber(d, dim) {
    return d * dim * 0.55 / (dim + 0.55 * d);
}

/**
 * @param {number} up
 * @param {number} height
 */
export function pullFor(up, height) {
    return up >= 0 ? Math.min(up, Math.max(0, height)) : -rubber(-up, 30);
}

/**
 * @param {number} pull
 * @param {number} vy
 * @param {number} threshold
 * @param {number} flick
 */
export function closes(pull, vy, threshold, flick) {
    return vy < flick && (pull >= threshold || vy < -flick);
}

/**
 * @param {number} y
 * @param {number} height
 * @param {number} head
 * @param {number} foot
 */
export function fromEdge(y, height, head, foot) {
    return y < head || y > height - foot;
}
