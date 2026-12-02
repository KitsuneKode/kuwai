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
 * True when a wheel event came from two-finger touchpad scrolling rather than
 * a discrete physical mouse wheel. On Qt 6.12.1 Wayland, physical wheels can
 * carry a nonzero pixelDelta with ScrollPhase.NoScrollPhase (0) and
 * PointerDevice.Mouse (1), whereas finger scrolling carries a non-zero
 * ScrollPhase or PointerDevice.TouchPad (4). Pixel-only events with zero
 * angleDelta are also treated as touch input.
 * @param {number} deviceType
 * @param {number} pixelY
 * @param {number} pixelX
 * @param {number} [phase]
 * @param {number} [angleY]
 * @param {number} [angleX]
 */
export function isTouchpadWheel(deviceType, pixelY, pixelX, phase = 0, angleY = 0, angleX = 0) {
    if (deviceType === 4) return true;
    if (phase !== undefined && phase !== 0) return true;
    return (pixelY !== 0 || pixelX !== 0) && angleY === 0 && angleX === 0;
}

/**
 * Physical finger-up delta from a touchpad/wheel event. On Wayland (Hyprland),
 * natural_scroll inverts the axis before Qt sees it without setting
 * event.inverted, so swiping fingers UP arrives as a negative delta.
 * Discrete physical mouse wheels (touch === false) step via angleDelta and
 * ignore Qt Wayland's synthesized pixelDelta; phased touchpad frames never
 * fall back to angleDelta when pixelDelta rounds to zero.
 * @param {number} pixelY
 * @param {number} angleY
 * @param {boolean} inverted
 * @param {boolean} natural
 * @param {boolean} [phased]
 * @param {boolean} [touch]
 */
export function wheelUpDelta(pixelY, angleY, inverted, natural, phased = false, touch = phased || (pixelY !== 0 && angleY === 0)) {
    const raw = phased ? (pixelY || 0) : (touch && pixelY !== 0 ? pixelY : (angleY || 0) / 3);
    if (raw === 0) return 0;
    return (inverted || natural ? -1 : 1) * raw;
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

/**
 * Where a closing panel lands. Straight home to the resting notch, every
 * time (a click outside, Esc, the notch, a swipe up), except one: Back
 * clicked on a panel opened from the island, with the pointer inside the
 * box the island's hover view grows into — then the hover view it came from.
 * Merely being over the panel's big box must never turn a close into a
 * stop at the hover size (it grew to 720×148, stalled, then shrank).
 * @param {{ backHome: boolean, hovered: boolean, inHoverBox: boolean }} p
 * @returns {"hover" | "rest"}
 */
export function closeLanding(p) {
    return p.backHome && p.hovered && p.inHoverBox ? "hover" : "rest";
}

/**
 * The panel's content as it closes, from its spring pv (1 open → 0 shut):
 * it fades over the first two thirds of the way home, in step with the shape
 * (same spring tier), so it is never cut off by a shape that already left
 * it, nor left floating at full strength in one that is nearly home.
 * @param {number} pv
 */
export function exitReveal(pv) {
    const t = Math.max(0, Math.min(1, (pv - 0.34) / 0.66));
    return t * t * (3 - 2 * t);
}

/**
 * Live exit opacity: fades with both the spring and the shrinking clip box
 * so still-opaque text is never sheared off by the closing shape.
 * @param {number} pv @param {number} liveH @param {number} panelH
 */
export function exitOpacity(pv, liveH, panelH) {
    const fit = Math.max(0, Math.min(1, (liveH / Math.max(1, panelH) - 0.80) / 0.18));
    return exitReveal(pv) * fit * fit * (3 - 2 * fit);
}

/**
 * The window keeps its expanded size until everything has come home: every
 * spring settled and the panel unloaded, then `hold` ms more, so the surface
 * never resizes (and re-centres) under a shape still moving.
 * @param {{ wanted: boolean, settled: boolean, loaded: boolean }} p
 */
export function holdsExpanded(p) {
    return !!p.wanted || !p.settled || !!p.loaded;
}
export const COLLAPSE_HOLD_MS = 120;
