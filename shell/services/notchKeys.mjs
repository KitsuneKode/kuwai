// @ts-check

import { KEY, MOD } from "./keynav.mjs";

export const CHAR = Object.freeze({ One: 0x31, Two: 0x32, Three: 0x33, C: 0x43, D: 0x44, M: 0x4d, P: 0x50, R: 0x52, S: 0x53 });

/**
 * @typedef {"" | "card" | "toasts" | "rail" | "menu"} Held
 * @typedef {{ held?: Held, card?: boolean, toasts?: number }} GrabState
 * @typedef {"release" | "card" | "toasts" | "rail"} Grab
 * @typedef {{ peek?: boolean, toasts?: number, card?: boolean, alarm?: boolean, banner?: boolean, moment?: boolean }} DismissState
 * @typedef {"" | "peek" | "toast" | "card" | "banner" | "moment"} DismissTarget
 * @typedef {{ jump?: string, file?: string, url?: string, focusClass?: string, hasDefault?: boolean,
 *   actions?: ReadonlyArray<{ id: string, text: string }>, critical?: boolean, otp?: string }} Openable
 * @typedef {{ kind: "otp" } | { kind: "action", id: string } | { kind: "open" } | { kind: "preview" }} Primary
 * @typedef {"toast" | "peek" | "rail" | "center"} Surface
 * @typedef {{ surface: Surface, actions?: number, canReply?: boolean, expanded?: boolean }} KeyContext
 * @typedef {{ cmd: string, index?: number, delta?: number }} KeyCommand
 */

/** @param {GrabState} s @returns {Grab} */
export function smartGrab(s) {
    if (s.held) return "release";
    if (s.card) return "card";
    if ((s.toasts || 0) > 0) return "toasts";
    return "rail";
}

/** @param {DismissState} s @returns {DismissTarget} */
export function dismissTarget(s) {
    if (s.peek) return "peek";
    if ((s.toasts || 0) > 0) return "toast";
    if (s.card && !s.alarm) return "card";
    if (s.banner) return "banner";
    if (s.moment) return "moment";
    return "";
}

export const RAIL_ORDER = Object.freeze(["music", "calc", "shelf", "min", "limits", "caffeine", "sys", "updates", "custom", "hidden-left", "hidden-right"]);

/** @param {ReadonlyArray<string>} live @param {boolean} asking @returns {string[]} */
export function railKinds(live, asking) {
    const set = new Set(live || []);
    const out = RAIL_ORDER.filter(k => set.has(k));
    if (!set.has("agents")) return out;
    return asking ? ["agents", ...out] : [...out, "agents"];
}

/** @param {ReadonlyArray<string>} kinds @param {string} current @param {number} delta @returns {string} */
export function railStep(kinds, current, delta) {
    if (!kinds || !kinds.length) return "";
    const at = kinds.indexOf(current);
    if (at < 0) return delta < 0 ? kinds[kinds.length - 1] : kinds[0];
    const n = kinds.length;
    return kinds[(((at + delta) % n) + n) % n];
}

/** @param {unknown} url @returns {boolean} */
function webUrl(url) { return /^https?:\/\//.test(String(url || "")); }

/** @param {Openable | null | undefined} item @returns {boolean} */
export function jumpable(item) {
    if (!item) return false;
    return !!item.jump || !!item.file || !!item.focusClass || !!item.hasDefault || webUrl(item.url);
}

/** @param {string} text @param {number} index @param {boolean} critical @returns {boolean} */
function emphatic(text, index, critical) {
    if (critical && index === 0) return true;
    return /^(allow|approve|accept|yes|confirm|ok|join|answer|install|update|restart now|stop)\b/.test(String(text || "").trim().toLowerCase());
}

/** @param {Openable | null | undefined} item @returns {Primary} */
export function primaryOf(item) {
    if (!item) return { kind: "preview" };
    if (item.otp) return { kind: "otp" };
    const acts = item.actions || [];
    const go = acts.findIndex((a, i) => emphatic(a.text, i, !!item.critical));
    if (go >= 0) return { kind: "action", id: acts[go].id };
    return jumpable(item) ? { kind: "open" } : { kind: "preview" };
}

/** @param {Openable | null | undefined} item @param {boolean} preview @returns {"open" | "preview"} */
export function centerEnter(item, preview) {
    return !preview && jumpable(item) ? "open" : "preview";
}

/** @param {number} modifiers @returns {boolean} */
function chorded(modifiers) { return !!(modifiers & (MOD.Control | MOD.Alt | MOD.Meta)); }

/** @param {number} key @param {number} modifiers @param {KeyContext} ctx @returns {KeyCommand} */
export function cardKey(key, modifiers, ctx) {
    const mods = modifiers || 0;
    if (key === KEY.Escape) return { cmd: "release" };
    if (chorded(mods)) return { cmd: "" };
    const shift = !!(mods & MOD.Shift);
    const s = ctx.surface;
    if (key === KEY.Return || key === KEY.Enter) return { cmd: shift ? "preview" : "primary" };
    if (key === KEY.Space) return { cmd: "primary" };
    if (key >= CHAR.One && key <= CHAR.Three) {
        const index = key - CHAR.One;
        return index < (ctx.actions || 0) ? { cmd: "action", index } : { cmd: "" };
    }
    if (key === CHAR.R) return ctx.canReply ? { cmd: "reply" } : { cmd: "" };
    if (key === CHAR.C) return { cmd: "copy" };
    if (key === CHAR.S) return { cmd: "snooze" };
    if (key === CHAR.P) return { cmd: "preview" };
    if (key === KEY.Delete && shift && s === "toast") return { cmd: "clear-all" };
    if (key === KEY.Delete || key === KEY.Backspace || key === CHAR.D) return { cmd: "dismiss" };
    if (key === KEY.Home || key === KEY.End) return s === "toast" || s === "rail" ? { cmd: "edge", delta: key === KEY.Home ? -1 : 1 } : { cmd: "" };
    if (key === KEY.Left || key === KEY.Right) {
        const delta = key === KEY.Right ? 1 : -1;
        return { cmd: s === "rail" ? "capsule" : "button", delta };
    }
    if (key === KEY.Down || key === KEY.Tab) {
        if (s === "peek") return key === KEY.Down && !ctx.expanded ? { cmd: "expand" } : { cmd: "button", delta: 1 };
        return { cmd: s === "rail" ? "row" : "walk", delta: 1 };
    }
    if (key === KEY.Up || key === KEY.Backtab) {
        if (s === "peek") return { cmd: "button", delta: -1 };
        return { cmd: s === "rail" ? "row" : "walk", delta: -1 };
    }
    if (key === CHAR.M && s === "rail") return { cmd: "menu" };
    return { cmd: "" };
}

/** @param {number} at @param {number} count @param {number} delta @returns {number} */
export function walk(at, count, delta) {
    if (count <= 0) return 0;
    const from = Math.max(0, Math.min(count - 1, at));
    return (((from + delta) % count) + count) % count;
}

/** @param {{ canReply?: boolean, actions?: number, otp?: boolean, primary?: string }} s @returns {string[][]} */
export function keyHints(s) {
    const out = [["↵", s.primary || "Open"]];
    const n = Math.min(3, s.actions || 0);
    if (n > 0) out.push([n === 1 ? "1" : "1–" + n, n === 1 ? "Action" : "Actions"]);
    if (s.canReply) out.push(["R", "Reply"]);
    out.push(["C", s.otp ? "Copy code" : "Copy"]);
    out.push(["⌫", "Dismiss"]);
    out.push(["Esc", "Done"]);
    return out;
}

/** @param {Primary} p @param {ReadonlyArray<{ id: string, text: string }>} [actions] @returns {string} */
export function primaryLabel(p, actions) {
    if (p.kind === "otp") return "Copy code";
    if (p.kind === "preview") return "Read";
    if (p.kind === "action") {
        const a = (actions || []).find(x => x.id === p.id);
        return a ? a.text : "Open";
    }
    return "Open";
}
