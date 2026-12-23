// @ts-check

/**
 * @param {number} y @param {number} height @param {number} top @param {number} view @param {number} reach
 * @returns {"now" | "soon" | "keep" | "far"}
 */
export function place(y, height, top, view, reach) {
    const away = Math.max(0, y - (top + view), top - (y + height));
    if (away <= 0) return "now";
    if (away <= view * reach) return "soon";
    return away <= view * reach * 2 ? "keep" : "far";
}

/** @param {number} sweptAt @param {number} top @param {number} view @param {number} reach @returns {boolean} */
export function moved(sweptAt, top, view, reach) {
    return Math.abs(top - sweptAt) >= view * reach / 3;
}

/** @param {number} y @param {number} was @param {number} top @param {number} sweptAt @returns {boolean} */
export function above(y, was, top, sweptAt) {
    return y < top || y + was <= sweptAt;
}

/**
 * @param {Record<string, number>} sizes @param {string} shape @param {number} height
 * @returns {Record<string, number>}
 */
export function learned(sizes, shape, height) {
    return height > 0 && !(sizes[shape] <= height) ? Object.assign({}, sizes, { [shape]: height }) : sizes;
}
