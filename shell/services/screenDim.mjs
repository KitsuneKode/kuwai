// @ts-check

export const FLOOR = 55;
export const CEIL = 95;
export const OFF = 100;
export const DEFAULT_LEVEL = 75;
export const OFF_AT = 98;
export const WARM_MIN = 1000;
export const NEUTRAL = 6500;
export const NIGHT_BELOW = 6400;

export const SCRIPT = 'apply() { hyprctl hyprsunset temperature "$1" >/dev/null 2>&1 || return 1; '
    + 'hyprctl hyprsunset gamma "$2" >/dev/null 2>&1 || return 1; '
    + 'if [ "$3" = 1 ]; then hyprctl hyprsunset identity >/dev/null 2>&1; fi; return 0; }; '
    + 'apply "$1" "$2" "$3" && exit 0; [ "$3" = 1 ] && exit 0; '
    + 'systemctl --user start hyprsunset.service || exit 1; '
    + 'i=0; while [ "$i" -lt 10 ]; do sleep 0.2; apply "$1" "$2" "$3" && exit 0; i=$((i + 1)); done; exit 1';

/**
 * @typedef {{ on: boolean, level: number }} DimState
 * @typedef {{ temperature: number, on: boolean, level: number, held?: boolean }} Plan
 */

/** @param {unknown} v @returns {number} */
export function clampLevel(v) {
    const n = Math.round(Number(v));
    if (typeof v === "boolean" || v === null || v === "" || !isFinite(n)) return DEFAULT_LEVEL;
    return Math.max(FLOOR, Math.min(CEIL, n));
}

/** @param {boolean} on @param {unknown} level @returns {number} */
export function gammaOf(on, level) {
    return on ? clampLevel(level) : OFF;
}

/** @param {unknown} v @returns {DimState} */
export function fromSlider(v) {
    const n = Number(v);
    if (!isFinite(n) || n >= OFF_AT) return { on: false, level: DEFAULT_LEVEL };
    return { on: true, level: clampLevel(n) };
}

/** @param {unknown} k @returns {number} */
export function clampTemperature(k) {
    const raw = Number(k);
    const n = Math.round(raw / 100) * 100;
    if (!isFinite(n) || !(raw > 0)) return NEUTRAL;
    return Math.max(WARM_MIN, Math.min(NEUTRAL, n));
}

/** @param {Plan} plan @returns {string[]} */
export function planArgs(plan) {
    if (plan.held) return [String(NEUTRAL), String(OFF), "1"];
    const t = clampTemperature(plan.temperature);
    const g = gammaOf(!!plan.on, plan.level);
    const neutral = t >= NIGHT_BELOW;
    const identity = neutral && g >= OFF;
    return [String(neutral ? NEUTRAL : t), String(g), identity ? "1" : "0"];
}

/** @param {Plan} plan @returns {string[]} */
export function argv(plan) {
    return ["sh", "-c", SCRIPT, "sh"].concat(planArgs(plan));
}

/** @param {boolean} on @param {unknown} level @returns {string} */
export function label(on, level) {
    return on ? clampLevel(level) + " %" : "Off";
}

/** @param {boolean} held @param {boolean} on @param {unknown} level @returns {string} */
export function heldLabel(held, on, level) {
    if (!held) return label(on, level);
    return on ? "Held · " + clampLevel(level) + " %" : "Held";
}
