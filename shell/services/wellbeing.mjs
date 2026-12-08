// @ts-check

/**
 * @typedef {{ activeMs: number, away: boolean, awaySince: number, lastAt: number, lastNudge: number }} WellbeingState
 * @typedef {{ enabled?: boolean, holdOff?: boolean, breakMins?: number }} BreakOptions
 * @typedef {{ show: boolean, mins: number, text?: string }} BreakNudge
 */

export const BREAK_RESET_MS = 5 * 60 * 1000;
export const NUDGE_COOLDOWN_MS = 20 * 60 * 1000;
export const TICK_MS = 60 * 1000;
export const SUSPEND_JUMP_MS = 150 * 1000;
const MAX_BACKDATE_MS = 3600 * 1000;

/** @param {number} now @param {boolean} [initialAway] @returns {WellbeingState} */
export function create(now, initialAway = false) {
    return { activeMs: 0, away: !!initialAway, awaySince: initialAway ? now : 0, lastAt: now, lastNudge: 0 };
}

/** @param {WellbeingState} state @param {number} now @returns {WellbeingState} */
export function advance(state, now) {
    const dt = now - state.lastAt;
    state.lastAt = now;
    if (dt <= 0 || state.away) return state;
    if (dt > SUSPEND_JUMP_MS) {
        if (dt >= BREAK_RESET_MS) {
            state.activeMs = 0;
            state.lastNudge = 0;
        }
        return state;
    }
    state.activeMs += dt;
    return state;
}

/** @param {WellbeingState} state @param {number} now @param {boolean} away @param {number} [backdateMs] @returns {WellbeingState} */
export function setAway(state, now, away, backdateMs = 0) {
    advance(state, now);
    const next = !!away;
    if (next === state.away) return state;
    if (next) {
        const back = Math.max(0, Math.min(Math.round(backdateMs || 0), MAX_BACKDATE_MS));
        state.activeMs -= Math.min(state.activeMs, back);
        state.away = true;
        state.awaySince = Math.max(0, now - back);
        return state;
    }
    const awayMs = state.awaySince > 0 ? Math.max(0, now - state.awaySince) : 0;
    state.away = false;
    state.awaySince = 0;
    if (awayMs >= BREAK_RESET_MS) {
        state.activeMs = 0;
        state.lastNudge = 0;
    }
    return state;
}

/** @param {WellbeingState} state @param {number} now @returns {WellbeingState} */
export function rest(state, now) {
    state.activeMs = 0;
    state.lastNudge = 0;
    state.lastAt = now;
    return state;
}

/** @param {number} mins @returns {string} */
export function formatOnScreen(mins) {
    const m = Math.max(0, Math.round(Number(mins) || 0));
    if (m < 60) return m + " min on screen";
    const h = Math.floor(m / 60);
    const rem = m % 60;
    return h + " h" + (rem ? " " + rem + " min" : "") + " on screen";
}

/** @param {WellbeingState} state @param {number} now @param {BreakOptions} opts @returns {BreakNudge} */
export function shouldNudgeBreak(state, now, opts) {
    advance(state, now);
    const mins = Math.round(state.activeMs / 60000);
    if (!opts.enabled || opts.holdOff || state.away) return { show: false, mins };
    const every = Math.max(20, opts.breakMins || 50);
    if (mins < every || (state.lastNudge > 0 && now - state.lastNudge < NUDGE_COOLDOWN_MS)) return { show: false, mins };
    state.lastNudge = now;
    return { show: true, mins, text: formatOnScreen(mins) };
}
