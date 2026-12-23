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

/**
 * @param {{ key: number, modifiers: number, isAutoRepeat: boolean, accepted: boolean }} e @param {() => void} run
 * @returns {boolean}
 */
export function press(e, run) {
    if (!activates(e.key) || chorded(e.modifiers)) return false;
    if (!e.isAutoRepeat) run();
    e.accepted = true;
    return true;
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

/**
 * @typedef {"left" | "right" | "up" | "down"} Direction
 * @typedef {{ x: number, y: number, w: number, h: number }} Box
 * @typedef {Box & { regions?: ReadonlyArray<unknown> }} Place
 */

/** @param {number} key @returns {Direction | ""} */
export function direction(key) {
    return key === KEY.Left ? "left" : key === KEY.Right ? "right" : key === KEY.Up ? "up" : key === KEY.Down ? "down" : "";
}

const SLACK = 1;
const SIDEWAYS = 2;
const INNER = 1e4;
const STEEP = 1e6;

/** @param {Box} outer @param {Box} inner @returns {boolean} */
function holds(outer, inner) {
    return inner.x >= outer.x - SLACK && inner.y >= outer.y - SLACK && inner.x + inner.w <= outer.x + outer.w + SLACK
        && inner.y + inner.h <= outer.y + outer.h + SLACK && inner.w * inner.h < outer.w * outer.h;
}

/** @param {Box} b @param {boolean} across @returns {{ a: number, z: number, s: number, e: number }} */
function spans(b, across) {
    return across ? { a: b.x, z: b.x + b.w, s: b.y, e: b.y + b.h } : { a: b.y, z: b.y + b.h, s: b.x, e: b.x + b.w };
}

/**
 * @param {Box} from @param {Box} to @param {Direction} dir
 * @returns {number}
 */
export function reach(from, to, dir) {
    const across = dir === "left" || dir === "right", ahead = dir === "right" || dir === "down";
    const f = spans(from, across), t = spans(to, across);
    const fromMid = (f.a + f.z) / 2, toMid = (t.a + t.z) / 2;
    if (holds(from, to)) return !ahead || (!across && t.a < fromMid) ? Infinity : (t.a - f.a) / INNER;
    if (holds(to, from)) return ahead || (!across && t.a > f.a - SLACK) ? Infinity : f.a - t.a;
    if (ahead ? toMid <= fromMid : toMid >= fromMid) return Infinity;
    const gap = ahead ? t.a - f.z : f.a - t.z;
    if (gap < -Math.min(f.z - f.a, t.z - t.a) / 2) return Infinity;
    const along = Math.max(0, gap);
    const side = Math.max(0, t.s - f.e, f.s - t.e);
    if (side <= along) return along + SIDEWAYS * side;
    return across ? Infinity : STEEP + along + SIDEWAYS * side;
}

/**
 * @param {Place} from @param {ReadonlyArray<Place>} places @param {Direction} dir @param {number} [lane]
 * @returns {number}
 */
export function nearest(from, places, dir, lane) {
    const across = dir === "left" || dir === "right";
    const line = lane === undefined || !Number.isFinite(lane) ? laneOf(from, dir, Infinity) : lane;
    const far = places.map(p => p === from ? Infinity : reach(from, p, dir));
    /** @param {Box} b @returns {number} */
    const depth = b => places.reduce((n, p) => n + (p !== b && holds(p, b) ? 1 : 0), 0);
    /** @param {Box} b @returns {number} */
    const off = b => { const t = spans(b, across); return line < t.s ? t.s - line : line > t.e ? line - t.e : 0; };
    for (const region of [...(from.regions || []), null]) {
        const pool = [];
        for (let i = 0; i < places.length; i++)
            if (Number.isFinite(far[i]) && (region === null || (places[i].regions || []).includes(region))) pool.push(i);
        if (!pool.length) continue;
        const first = pool.reduce((a, b) => far[b] < far[a] ? b : a);
        const f = spans(places[first], across), within = holds(from, places[first]), level = depth(from) + (within ? 1 : 0);
        const row = pool.filter(i => {
            if (holds(from, places[i]) !== within || (far[i] >= STEEP) !== (far[first] >= STEEP)) return false;
            const t = spans(places[i], across);
            return Math.min(t.z, f.z) - Math.max(t.a, f.a) >= Math.min(t.z - t.a, f.z - f.a) / 2;
        });
        const peers = row.filter(i => depth(places[i]) === level);
        return (peers.length ? peers : row).reduce((a, b) => off(places[b]) < off(places[a]) || (off(places[b]) === off(places[a]) && far[b] < far[a]) ? b : a);
    }
    return -1;
}

/**
 * @param {Box} from @param {Direction} dir @param {number} room
 * @returns {number}
 */
export function laneOf(from, dir, room) {
    if (dir === "left" || dir === "right") return from.y + from.h / 2;
    return from.w > room / 2 ? from.x : from.x + from.w / 2;
}

/**
 * @param {ReadonlyArray<{ group: unknown, kept?: boolean }>} stops @param {number} at @param {boolean} forward
 * @returns {number}
 */
export function tabTo(stops, at, forward) {
    const units = [];
    const seen = new Map();
    for (let i = 0; i < stops.length; i++) {
        const g = stops[i].group;
        if (!g) { units.push(i); continue; }
        if (!seen.has(g)) { seen.set(g, units.length); units.push(i); }
        else if (stops[i].kept) units[seen.get(g)] = i;
    }
    if (!units.length) return -1;
    const g = at >= 0 && at < stops.length ? stops[at].group : null;
    const here = at < 0 ? -1 : g ? seen.get(g) : units.indexOf(at);
    if (here === undefined || here < 0) return units[forward ? 0 : units.length - 1];
    return units[(here + (forward ? 1 : units.length - 1)) % units.length];
}

/**
 * @param {ReadonlyArray<Place>} places @param {number} from
 * @returns {Set<number>}
 */
export function reachable(places, from) {
    const seen = new Set([from]), todo = [from];
    /** @type {Direction[]} */
    const ways = ["left", "right", "up", "down"];
    while (todo.length) {
        const i = /** @type {number} */ (todo.pop());
        for (const d of ways) {
            const n = nearest(places[i], places, d);
            if (n >= 0 && !seen.has(n)) { seen.add(n); todo.push(n); }
        }
    }
    return seen;
}

export const LETTERS = Object.freeze({ n: "Next", p: "Previous", r: "Check again", t: "Today", "+": "One minute more" });

/**
 * @typedef {{ k: string, t: string, run: () => void }} Letter
 * @param {ReadonlyArray<Letter> | null | undefined} letters @param {string} text @param {number} modifiers
 * @returns {Letter | null}
 */
export function letterAt(letters, text, modifiers) {
    if (!letters || !printable(text, modifiers)) return null;
    const typed = text === "=" ? "+" : text.toLowerCase();
    return letters.find(l => l.k.toLowerCase() === typed) || null;
}
