// @ts-check

/** @param {number} dx @param {number} dy @param {string} currentAxis @param {number} [threshold] */
export function lockAxis(dx, dy, currentAxis, threshold) {
    if (currentAxis === "x" || currentAxis === "y") return currentAxis;
    const minMove = threshold === undefined ? 6 : threshold;
    const ax = Math.abs(dx), ay = Math.abs(dy);
    if (ax < minMove && ay < minMove) return "";
    return ax >= ay ? "x" : "y";
}

/**
 * @param {{
 *   axis: string,
 *   rawX: number,
 *   rawY: number,
 *   pullY: number,
 *   vx: number,
 *   vy: number,
 *   pullLine: number,
 *   dismissible: boolean,
 *   carousel?: boolean,
 *   swipeThreshold: number,
 *   swipeFlick: number
 * }} p
 */
export function pillSwipeOutcome(p) {
    if (p.axis === "x") {
        const dismissDist = p.swipeThreshold * 0.65;
        const dismissVel = -p.swipeFlick * 1000 * 0.6;
        const stepDist = p.swipeThreshold * 0.55;
        const stepVel = p.swipeFlick * 1000 * 0.5;
        if (p.carousel && (p.rawX >= stepDist || p.vx >= stepVel)) return "next";
        if (p.carousel && (p.rawX <= -stepDist || p.vx <= -stepVel)) return "prev";
        if (p.dismissible && (p.rawX <= -dismissDist || p.vx <= dismissVel)) return "dismiss";
        return "none";
    }
    if (p.axis === "y" || p.axis === "") {
        const upDist = p.swipeThreshold * 0.45;
        const upVel = -p.swipeFlick * 1000 * 0.6;
        if (p.dismissible && (p.rawY <= -upDist || p.vy <= upVel)) return "dismissUp";
        if (p.pullY >= p.pullLine || p.vy / 1000 > p.swipeFlick) return "open";
    }
    return "none";
}

/**
 * @param {{
 *   axis: string,
 *   rawX: number,
 *   vx: number,
 *   hasHidden: boolean,
 *   askCarousel?: boolean,
 *   usageCarousel?: boolean,
 *   mediaOnStage: boolean,
 *   mediaDetached: boolean,
 *   splitOn: boolean,
 *   swipeThreshold: number,
 *   swipeFlick: number
 * }} p
 */
export function notchSwipeOutcome(p) {
    if (p.axis !== "x") return "none";
    const dist = p.swipeThreshold * 0.65;
    const vel = p.swipeFlick * 1000 * 0.6;
    const left = p.rawX <= -dist || p.vx <= -vel;
    const right = p.rawX >= dist || p.vx >= vel;
    if (right) {
        if (p.hasHidden) return "restoreHidden";
        if (p.askCarousel) return "nextAsk";
        if (p.usageCarousel) return "nextUsage";
        if (p.splitOn && p.mediaDetached) return "attachMedia";
        return "none";
    }
    if (left) {
        if (p.splitOn && p.mediaOnStage && !p.mediaDetached) return "detachMedia";
        if (p.askCarousel) return "prevAsk";
        if (p.usageCarousel) return "prevUsage";
        return "none";
    }
    return "none";
}
