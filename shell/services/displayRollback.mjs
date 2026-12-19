// @ts-check
/**
 * @typedef {Record<string, Record<string, string>>} SnapshotMap
 * @typedef {{ active: boolean, secondsLeft: number, lastScreen: string, snapshots: SnapshotMap }} RollbackState
 */
export const DEFAULT_ROLLBACK_SECONDS = 15;

/** @param {{name:string,pending:boolean,deadline:number,changeId:string}[]} rows */
export function observedRollback(rows, now = Date.now()) {
    let result = emptyRollback();
    let left = Infinity;
    for (const row of rows) {
        if (!row.pending || !/^[A-Za-z0-9_-]+$/.test(row.name) || !/^[1-9][0-9]*$/.test(row.changeId)) continue;
        const remaining = Math.ceil(row.deadline - now / 1000);
        if (!Number.isFinite(remaining) || remaining <= 0) continue;
        left = Math.min(left, remaining, DEFAULT_ROLLBACK_SECONDS);
        result = beginRollback(result, row.name, "mode", row.changeId, left);
    }
    return result;
}

/** @param {RollbackState} offered @param {RollbackState} current */
export function samePreview(offered, current) {
    const names = Object.keys(offered.snapshots);
    return offered.active && current.active && names.length > 0 &&
        names.length === Object.keys(current.snapshots).length &&
        names.every(name => !!offered.snapshots[name].mode && offered.snapshots[name].mode === current.snapshots[name]?.mode);
}

/** @returns {RollbackState} */
export function emptyRollback() {
    return {
        active: false,
        secondsLeft: 0,
        lastScreen: "",
        snapshots: {}
    };
}

/** @param {SnapshotMap | null | undefined} snapshots @returns {SnapshotMap} */
export function cloneSnapshots(snapshots) {
    /** @type {SnapshotMap} */
    const out = {};
    if (!snapshots || typeof snapshots !== "object") return out;
    for (const name of Object.keys(snapshots)) {
        const entry = snapshots[name];
        if (entry && typeof entry === "object") out[name] = Object.assign({}, entry);
    }
    return out;
}

/**
 * @param {RollbackState | null | undefined} state
 * @param {string} screen
 * @param {string} field
 * @param {string | number | null | undefined} prevValue
 * @param {number} [seconds]
 * @returns {RollbackState}
 */
export function beginRollback(state, screen, field, prevValue, seconds) {
    const timeout = typeof seconds === "number" && Number.isFinite(seconds) && seconds > 0 ? Math.round(seconds) : DEFAULT_ROLLBACK_SECONDS;
    const target = String(screen || "").trim();
    if (!target) return state || emptyRollback();
    const snapshots = cloneSnapshots(state && state.snapshots);
    if (field === "scale" || field === "rate" || field === "mode") {
        const existing = snapshots[target] ? Object.assign({}, snapshots[target]) : {};
        if (!(field in existing)) existing[field] = prevValue !== undefined && prevValue !== null ? String(prevValue) : "";
        snapshots[target] = existing;
        return {
            active: true,
            secondsLeft: timeout,
            lastScreen: target,
            snapshots: snapshots
        };
    }
    if (field === "reset") {
        delete snapshots[target];
        const remaining = Object.keys(snapshots);
        if (remaining.length === 0) return emptyRollback();
        return {
            active: true,
            secondsLeft: state && state.secondsLeft > 0 ? state.secondsLeft : timeout,
            lastScreen: remaining[remaining.length - 1],
            snapshots: snapshots
        };
    }
    return state || emptyRollback();
}

/** @param {RollbackState | null | undefined} state @returns {{ state: RollbackState, expired: boolean, screens: string[] }} */
export function tickRollback(state) {
    if (!state || !state.active) {
        return { state: emptyRollback(), expired: false, screens: [] };
    }
    const next = Math.max(0, (Number(state.secondsLeft) || 0) - 1);
    if (next <= 0) {
        const screens = Object.keys(state.snapshots || {});
        return { state: emptyRollback(), expired: true, screens: screens };
    }
    return {
        state: {
            active: true,
            secondsLeft: next,
            lastScreen: state.lastScreen || "",
            snapshots: cloneSnapshots(state.snapshots)
        },
        expired: false,
        screens: []
    };
}

/** @param {RollbackState | null | undefined} state @returns {{ state: RollbackState, screens: string[] }} */
export function confirmRollback(state) {
    const screens = state && state.snapshots ? Object.keys(state.snapshots) : [];
    return { state: emptyRollback(), screens: screens };
}

/** @param {RollbackState | null | undefined} state @returns {{ state: RollbackState, screens: string[], snapshots: SnapshotMap }} */
export function revertRollback(state) {
    const snapshots = cloneSnapshots(state && state.snapshots);
    const screens = Object.keys(snapshots);
    return { state: emptyRollback(), screens: screens, snapshots: snapshots };
}

/** @param {RollbackState | null | undefined} state @returns {string} */
export function rollbackTitle(state) {
    if (!state || !state.active) return "";
    const screens = Object.keys(state.snapshots || {});
    if (screens.length === 1) return "Keep display change on " + screens[0] + "?";
    if (screens.length > 1) return "Keep display changes on " + screens.length + " screens?";
    return "Keep display change?";
}

/** @param {RollbackState | null | undefined} state @returns {string} */
export function rollbackDetail(state) {
    if (!state || !state.active) return "";
    return "Reverting in " + Math.max(0, Number(state.secondsLeft) || 0) + "s";
}
