// @ts-check

export const KEY = Object.freeze({
    Escape: 0x01000000, Tab: 0x01000001, Backtab: 0x01000002, Backspace: 0x01000003,
    Return: 0x01000004, Enter: 0x01000005, Delete: 0x01000007,
    Home: 0x01000010, End: 0x01000011, Left: 0x01000012, Up: 0x01000013, Right: 0x01000014, Down: 0x01000015,
    PageUp: 0x01000016, PageDown: 0x01000017, Menu: 0x01000055, F10: 0x01000039, Space: 0x20,
    Digit1: 0x31, Digit9: 0x39, BracketLeft: 0x5b, BracketRight: 0x5d,
});

export const MOD = Object.freeze({ Shift: 0x02000000, Control: 0x04000000, Alt: 0x08000000, Meta: 0x10000000 });

/**
 * @typedef {{ axis?: "vertical" | "horizontal" | "grid", columns?: number, page?: number, wrap?: boolean,
 *   rtl?: boolean, skip?: ((index: number) => boolean) | null }} MoveOptions
 */

/** @param {number} key @returns {boolean} */
export function activates(key) {
    return key === KEY.Return || key === KEY.Enter || key === KEY.Space;
}

/** @param {number} modifiers @returns {boolean} */
export function chorded(modifiers) {
    return !!(modifiers & (MOD.Control | MOD.Alt | MOD.Meta));
}

/** @param {number} modifiers @returns {boolean} */
export function bare(modifiers) {
    return !((modifiers || 0) & (MOD.Control | MOD.Alt | MOD.Meta | MOD.Shift));
}

/** @param {string} text @param {number} modifiers @returns {boolean} */
export function printable(text, modifiers) {
    if (chorded(modifiers || 0)) return false;
    const t = String(text || "");
    return t.length === 1 && t > " " && t !== "\u007f";
}

/** @param {number} key @param {MoveOptions} [opts] @returns {number} */
function delta(key, opts) {
    const axis = (opts && opts.axis) || "vertical";
    const cols = Math.max(1, (opts && opts.columns) || 1);
    const page = Math.max(1, (opts && opts.page) || 1);
    const across = axis === "horizontal" || axis === "grid";
    const down = axis === "vertical" || axis === "grid";
    const rtl = !!(opts && opts.rtl);
    if (across && key === KEY.Right) return rtl ? -1 : 1;
    if (across && key === KEY.Left) return rtl ? 1 : -1;
    if (down && key === KEY.Down) return axis === "grid" ? cols : 1;
    if (down && key === KEY.Up) return axis === "grid" ? -cols : -1;
    if (axis !== "horizontal" && key === KEY.PageDown) return page * (axis === "grid" ? cols : 1);
    if (axis !== "horizontal" && key === KEY.PageUp) return -page * (axis === "grid" ? cols : 1);
    if (key === KEY.Home) return -Infinity;
    if (key === KEY.End) return Infinity;
    return 0;
}

/** @param {number} key @param {MoveOptions} [opts] @returns {boolean} */
export function navigates(key, opts) {
    return delta(key, opts) !== 0;
}

/**
 * @param {number} key @param {number} index @param {number} count @param {MoveOptions} [opts]
 * @returns {number}
 */
export function move(key, index, count, opts) {
    const n = Math.max(0, Math.floor(count || 0));
    const d = delta(key, opts);
    if (!d || !n) return -1;
    const skip = opts && opts.skip ? opts.skip : () => false;
    /** @param {number} from @param {number} dir @returns {number} */
    const near = (from, dir) => {
        for (let i = from; i >= 0 && i < n; i += dir) if (!skip(i)) return i;
        for (let i = from - dir; i >= 0 && i < n; i -= dir) if (!skip(i)) return i;
        return -1;
    };
    if (d === -Infinity) return near(0, 1);
    if (d === Infinity) return near(n - 1, -1);
    const dir = d > 0 ? 1 : -1;
    if (index < 0 || index >= n) return near(dir > 0 ? 0 : n - 1, dir);
    const cols = Math.max(1, (opts && opts.columns) || 1);
    const rowStep = !!opts && opts.axis === "grid" && Math.abs(d) === cols;
    const single = Math.abs(d) === 1 || rowStep;
    if (!single) return near(Math.max(0, Math.min(n - 1, index + d)), dir);
    if (rowStep && cols > 1 && index + d >= n) {
        if (Math.floor(index / cols) >= Math.floor((n - 1) / cols)) return index;
        const last = near(n - 1, -1);
        return Math.floor(last / cols) > Math.floor(index / cols) ? last : index;
    }
    const wrap = !!(opts && opts.wrap) && Math.abs(d) === 1;
    let at = index;
    for (let k = 0; k < n; k++) {
        at += d;
        if (at < 0 || at >= n) {
            if (!wrap) return index;
            at = (at + n) % n;
        }
        if (at === index) return index;
        if (!skip(at)) return at;
    }
    return index;
}

/**
 * @param {string[]} labels @param {number} from @param {string} typed
 * @param {((index: number) => boolean) | null} [skip]
 * @returns {number}
 */
export function typeahead(labels, from, typed, skip) {
    const want = String(typed || "").toLowerCase();
    const n = labels ? labels.length : 0;
    if (!want.trim() || !n) return from;
    const startAt = want.length > 1 && from >= 0 ? 0 : 1;
    for (let k = startAt; k < n + startAt; k++) {
        const i = ((from < 0 ? -1 : from) + k + n) % n;
        if (skip && skip(i)) continue;
        if (String(labels[i] || "").trim().toLowerCase().startsWith(want)) return i;
    }
    return from;
}

/** @param {string} buffer @param {string} text @param {number} sinceMs @param {number} [windowMs] @returns {string} */
export function extendBuffer(buffer, text, sinceMs, windowMs) {
    return sinceMs <= (windowMs || 700) && buffer ? buffer + text : text;
}

/**
 * @param {number} key @param {number} modifiers
 * @returns {"next" | "previous" | ""}
 */
export function tabStep(key, modifiers) {
    if (chorded(modifiers)) return "";
    if (key === KEY.Backtab || (key === KEY.Tab && (modifiers & MOD.Shift))) return "previous";
    if (key === KEY.Tab) return "next";
    return "";
}

/**
 * @param {number} key @param {number} modifiers
 * @returns {"next" | "previous" | ""}
 */
export function tabCycle(key, modifiers) {
    const m = modifiers || 0;
    if (!(m & MOD.Control) || (m & (MOD.Alt | MOD.Meta))) return "";
    if (key === KEY.Backtab || (key === KEY.Tab && (m & MOD.Shift))) return "previous";
    if (key === KEY.Tab) return "next";
    return "";
}

/** @param {number} key @param {number} modifiers @param {number} count @returns {number} */
export function digitTab(key, modifiers, count) {
    const m = modifiers || 0;
    if (!(m & MOD.Control) || (m & (MOD.Alt | MOD.Meta | MOD.Shift))) return -1;
    if (key < KEY.Digit1 || key > KEY.Digit9) return -1;
    const at = key - KEY.Digit1;
    return at < Math.max(0, Math.floor(count || 0)) ? at : -1;
}

/**
 * @param {number} key @param {number} modifiers @param {boolean} typing
 * @returns {"next" | "previous" | ""}
 */
export function bracketStep(key, modifiers, typing) {
    if (typing || chorded(modifiers || 0)) return "";
    if (key === KEY.BracketLeft) return "previous";
    if (key === KEY.BracketRight) return "next";
    return "";
}

/** @param {number} index @param {number} count @param {"next" | "previous" | ""} step @returns {number} */
export function cycleIndex(index, count, step) {
    const n = Math.max(0, Math.floor(count || 0));
    if (!n) return -1;
    const at = index >= 0 && index < n ? index : step === "previous" ? 0 : n - 1;
    if (step === "next") return (at + 1) % n;
    if (step === "previous") return (at + n - 1) % n;
    return at;
}

/**
 * @typedef {{ x: number, y: number, seq: number, pick: boolean }} HoverState
 */

/**
 * @param {HoverState | null} prev @param {number} x @param {number} y @param {number} keySeq @param {number} slop
 * @returns {HoverState}
 */
export function hoverStep(prev, x, y, keySeq, slop) {
    if (!prev || prev.x < 0 || prev.y < 0) return { x, y, seq: keySeq, pick: false };
    const dist = Math.max(Math.abs(x - prev.x), Math.abs(y - prev.y));
    if (keySeq !== prev.seq) {
        if (dist <= Math.max(0, slop || 0)) return { x: prev.x, y: prev.y, seq: prev.seq, pick: false };
        return { x, y, seq: keySeq, pick: true };
    }
    return { x, y, seq: keySeq, pick: dist >= 1 };
}

/** @param {number} key @param {number} modifiers @returns {boolean} */
export function opensMenu(key, modifiers) {
    return key === KEY.Menu || (key === KEY.F10 && !!(modifiers & MOD.Shift));
}
