// @ts-check

export const CLOSE_REASONS = Object.freeze([
    "escape",
    "outside",
    "focus-out",
    "select",
    "program",
]);

/**
 * @typedef {"escape" | "outside" | "focus-out" | "select" | "program"} CloseReason
 * @typedef {{
 *   id: string,
 *   owner?: any,
 *   returnFocus?: any,
 *   escape?: boolean,
 *   outside?: boolean,
 *   focusOut?: boolean,
 *   passThrough?: boolean,
 *   onBeforeClose?: ((reason: CloseReason) => boolean) | null,
 *   onClose?: ((reason: CloseReason, focusTarget: any) => void) | null
 * }} DismissEntryInput
 * @typedef {{
 *   id: string,
 *   owner: any,
 *   returnFocus: any,
 *   escape: boolean,
 *   outside: boolean,
 *   focusOut: boolean,
 *   passThrough: boolean,
 *   onBeforeClose: ((reason: CloseReason) => boolean) | null,
 *   onClose: ((reason: CloseReason, focusTarget: any) => void) | null
 * }} DismissEntry
 * @typedef {{
 *   closed: boolean,
 *   handled: boolean,
 *   declined: boolean,
 *   passThrough: boolean,
 *   reason: CloseReason,
 *   id: string,
 *   focusTarget: any
 * }} DismissResult
 */

/** @param {string} reason @returns {CloseReason} */
export function normalizeReason(reason) {
    return typeof reason === "string" && CLOSE_REASONS.indexOf(reason) >= 0
        ? /** @type {CloseReason} */ (reason)
        : "program";
}

/** @param {any} item @returns {boolean} */
export function defaultIsAlive(item) {
    if (!item || typeof item !== "object") return false;
    if (item._destroyed === true || item.destroyed === true) return false;
    if (item.visible === false || item.enabled === false) return false;
    return true;
}

/**
 * @param {DismissEntry | null} entry
 * @param {((item: any) => boolean) | null} [isAlive]
 * @returns {any}
 */
export function resolveFocusTarget(entry, isAlive) {
    if (!entry) return null;
    const alive = typeof isAlive === "function" ? isAlive : defaultIsAlive;
    if (entry.returnFocus && alive(entry.returnFocus)) return entry.returnFocus;
    if (entry.owner && alive(entry.owner)) return entry.owner;
    return null;
}

export function createStack() {
    /** @type {DismissEntry[]} */
    let items = [];

    /** @param {string} id @returns {number} */
    function indexOfId(id) {
        const key = String(id || "");
        for (let i = 0; i < items.length; i++) {
            if (items[i].id === key) return i;
        }
        return -1;
    }

    /** @param {DismissEntryInput} input @returns {DismissEntry} */
    function push(input) {
        const spec = input || /** @type {DismissEntryInput} */ ({ id: "" });
        const id = String(spec.id || "");
        const idx = indexOfId(id);
        if (idx >= 0) items.splice(idx, 1);
        /** @type {DismissEntry} */
        const entry = {
            id: id,
            owner: spec.owner !== undefined ? spec.owner : null,
            returnFocus: spec.returnFocus !== undefined ? spec.returnFocus : null,
            escape: spec.escape !== false,
            outside: spec.outside !== false,
            focusOut: spec.focusOut === true,
            passThrough: spec.passThrough === true,
            onBeforeClose: typeof spec.onBeforeClose === "function" ? spec.onBeforeClose : null,
            onClose: typeof spec.onClose === "function" ? spec.onClose : null,
        };
        items.push(entry);
        return entry;
    }

    /** @param {string} id @returns {DismissEntry | null} */
    function remove(id) {
        const idx = indexOfId(id);
        if (idx < 0) return null;
        return items.splice(idx, 1)[0];
    }

    /** @returns {DismissEntry | null} */
    function top() {
        return items.length ? items[items.length - 1] : null;
    }

    /** @returns {number} */
    function depth() {
        return items.length;
    }

    /** @param {string} id @returns {boolean} */
    function has(id) {
        return indexOfId(id) >= 0;
    }

    /** @returns {DismissEntry[]} */
    function entries() {
        return items.slice();
    }

    /**
     * @param {string} [id]
     * @param {string} [reason]
     * @param {((item: any) => boolean) | null} [isAlive]
     * @returns {DismissResult}
     */
    function close(id, reason, isAlive) {
        const r = normalizeReason(reason || "program");
        const idx = id ? indexOfId(id) : items.length - 1;
        if (idx < 0 || idx >= items.length) {
            return {
                closed: false,
                handled: false,
                declined: false,
                passThrough: r === "outside",
                reason: r,
                id: "",
                focusTarget: null,
            };
        }
        const entry = items[idx];
        if (r === "escape" && !entry.escape) {
            return {
                closed: false,
                handled: true,
                declined: true,
                passThrough: false,
                reason: r,
                id: entry.id,
                focusTarget: null,
            };
        }
        if (r === "outside" && !entry.outside) {
            return {
                closed: false,
                handled: !entry.passThrough,
                declined: true,
                passThrough: entry.passThrough,
                reason: r,
                id: entry.id,
                focusTarget: null,
            };
        }
        if (r === "focus-out" && !entry.focusOut) {
            return {
                closed: false,
                handled: false,
                declined: true,
                passThrough: false,
                reason: r,
                id: entry.id,
                focusTarget: null,
            };
        }
        if (entry.onBeforeClose && entry.onBeforeClose(r) === false) {
            return {
                closed: false,
                handled: true,
                declined: true,
                passThrough: r === "outside" ? entry.passThrough : false,
                reason: r,
                id: entry.id,
                focusTarget: null,
            };
        }
        items.splice(idx, 1);
        const focusTarget = resolveFocusTarget(entry, isAlive);
        if (entry.onClose) entry.onClose(r, focusTarget);
        return {
            closed: true,
            handled: true,
            declined: false,
            passThrough: r === "outside" ? entry.passThrough : false,
            reason: r,
            id: entry.id,
            focusTarget: focusTarget,
        };
    }

    /** @param {((item: any) => boolean) | null} [isAlive] @returns {DismissResult} */
    function handleEscape(isAlive) {
        const cur = top();
        if (!cur) {
            return {
                closed: false,
                handled: false,
                declined: false,
                passThrough: false,
                reason: "escape",
                id: "",
                focusTarget: null,
            };
        }
        return close(cur.id, "escape", isAlive);
    }

    /** @param {((item: any) => boolean) | null} [isAlive] @returns {DismissResult} */
    function handleOutside(isAlive) {
        const cur = top();
        if (!cur) {
            return {
                closed: false,
                handled: false,
                declined: false,
                passThrough: true,
                reason: "outside",
                id: "",
                focusTarget: null,
            };
        }
        return close(cur.id, "outside", isAlive);
    }

    /**
     * @param {string} [id]
     * @param {((item: any) => boolean) | null} [isAlive]
     * @returns {DismissResult}
     */
    function handleFocusOut(id, isAlive) {
        const cur = top();
        const targetId = id || (cur ? cur.id : "");
        if (!targetId) {
            return {
                closed: false,
                handled: false,
                declined: false,
                passThrough: false,
                reason: "focus-out",
                id: "",
                focusTarget: null,
            };
        }
        return close(targetId, "focus-out", isAlive);
    }

    function clear() {
        items = [];
    }

    return {
        push,
        remove,
        top,
        depth,
        has,
        entries,
        close,
        handleEscape,
        handleOutside,
        handleFocusOut,
        clear,
    };
}

export const defaultStack = createStack();

/** @param {DismissEntryInput} input @returns {DismissEntry} */
export function push(input) { return defaultStack.push(input); }
/** @param {string} id @returns {DismissEntry | null} */
export function remove(id) { return defaultStack.remove(id); }
/** @returns {DismissEntry | null} */
export function top() { return defaultStack.top(); }
/** @returns {number} */
export function depth() { return defaultStack.depth(); }
/** @param {string} id @returns {boolean} */
export function has(id) { return defaultStack.has(id); }
/** @param {string} [id] @param {string} [reason] @param {((item: any) => boolean) | null} [isAlive] @returns {DismissResult} */
export function close(id, reason, isAlive) { return defaultStack.close(id, reason, isAlive); }
/** @param {((item: any) => boolean) | null} [isAlive] @returns {DismissResult} */
export function handleEscape(isAlive) { return defaultStack.handleEscape(isAlive); }
/** @param {((item: any) => boolean) | null} [isAlive] @returns {DismissResult} */
export function handleOutside(isAlive) { return defaultStack.handleOutside(isAlive); }
/** @param {string} [id] @param {((item: any) => boolean) | null} [isAlive] @returns {DismissResult} */
export function handleFocusOut(id, isAlive) { return defaultStack.handleFocusOut(id, isAlive); }
export function clear() { defaultStack.clear(); }
