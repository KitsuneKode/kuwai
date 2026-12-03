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
 *   mergeable?: boolean,
 *   swipeThreshold: number,
 *   swipeFlick: number
 * }} p
 * @returns {"next" | "prev" | "merge" | "dismiss" | "dismissUp" | "open" | "none"}
 */
export function pillSwipeOutcome(p) {
    if (p.axis === "x") {
        const dismissDist = p.swipeThreshold * 0.65;
        const dismissVel = -p.swipeFlick * 1000 * 0.6;
        const stepDist = p.swipeThreshold * 0.55;
        const stepVel = p.swipeFlick * 1000 * 0.5;
        const left = p.rawX <= -stepDist || p.vx <= -stepVel;
        if (p.mergeable && left) return "merge";
        if (p.carousel && (p.rawX >= stepDist || p.vx >= stepVel)) return "next";
        if (p.carousel && left) return "prev";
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
 *   hiddenLeft?: number,
 *   hiddenRight?: number,
 *   askCarousel?: boolean,
 *   usageCarousel?: boolean,
 *   mediaOnStage: boolean,
 *   mediaDetached: boolean,
 *   canAttach?: boolean,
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
    const sided = p.hiddenLeft !== undefined || p.hiddenRight !== undefined;
    if (right) {
        if (p.askCarousel) return "nextAsk";
        if (p.usageCarousel) return "nextUsage";
        if (p.splitOn && p.mediaDetached && p.canAttach !== false) return "attachMedia";
        if (sided ? (p.hiddenRight || 0) > 0 : p.hasHidden) return sided ? "restoreRight" : "restoreHidden";
        return "none";
    }
    if (left) {
        if (p.splitOn && p.mediaOnStage && !p.mediaDetached) return "detachMedia";
        if (p.askCarousel) return "prevAsk";
        if (p.usageCarousel) return "prevUsage";
        if (sided ? (p.hiddenLeft || 0) > 0 : p.hasHidden) return sided ? "restoreLeft" : "restoreHidden";
        return "none";
    }
    return "none";
}

/**
 * Where the music sits with separate pills on: beside the notch (its own
 * capsule) or in it. A screen you aren't on keeps the notch for the time,
 * so its music is always aside; the one you're on takes it back when you
 * merge it (and hands it on by itself after a while, mediaFolds).
 * @param {{ split: boolean, detached: boolean, focused: boolean }} p
 */
export function mediaAside(p) {
    return !!p.split && (!!p.detached || !p.focused);
}

/** The music may come back into this screen's notch (← on its capsule, → on the notch). @param {{ split: boolean, detached: boolean, focused: boolean }} p */
export function canAttachMedia(p) {
    return !!p.split && !!p.detached && !!p.focused;
}

/**
 * The music in the notch of the screen you're on hands itself to its capsule
 * after `MEDIA_FOLD_MS` (the time comes back), waiting while you're on the
 * island or a panel is open; never with separate pills off, or once a long
 * pause has taken it out of the notch anyway.
 * @param {{ split: boolean, focused: boolean, onStage: boolean, hovered: boolean, panel: boolean, grown: boolean, stale: boolean }} p
 */
export function mediaFolds(p) {
    return !!p.split && !!p.focused && !!p.onStage && !p.hovered && !p.panel && !p.grown && !p.stale;
}
export const MEDIA_FOLD_MS = 10000;
