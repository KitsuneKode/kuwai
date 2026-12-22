// @ts-check
import { bytes, fromMiB } from "./sizes.mjs";
import { iconOf } from "../config/agentRegistry.mjs";

/** A row from bin/kuwai-procs (only what this reads).
 * @typedef {{ pid: number, name: string, user?: string, mine?: boolean, protected?: boolean, system?: boolean, cpu?: number,
 *   memMB?: number, ports?: number[], app?: string, exe?: string, group?: number, inside?: string, tabs?: number, term?: string,
 *   proto?: string, addr?: string }} Proc */

/** @param {unknown} s */
export function norm(s) { return String(s || "").toLowerCase().replace(/[^a-z0-9]/g, ""); }

/** @param {string} name */
export function logo(name) {
    switch (norm(name)) {
    case "bun": return "brands/bun.svg";
    case "cloudflared": case "cloudflare": return "brands/cloudflare.svg";
    case "nextjs": case "nextserver": case "nextjsserver": return "brands/nextdotjs.svg";
    case "nvim": return "brands/neovim.svg";
    case "kuwai": case "kuwaishell": return "brand/kuwai-mark-on-dark.svg";
    default: return iconOf(name) ? "brands/" + iconOf(name) + ".svg" : "";
    }
}

/** How ending it is offered: "none" (another user's, one the session needs, or no owner to be seen), "hold" (a
 * whole app, or one of the system's own), "press" (a process of yours: one ↵).
 * @param {Proc} p @returns {"none" | "hold" | "press"} */
export function endKind(p) {
    if (!p.pid || !p.mine || p.protected) return "none";
    return p.system || (p.group || 0) > 1 ? "hold" : "press";
}

/** What a row is called: the app, the program in a terminal, else the process.
 * @param {Proc} p */
export function title(p) {
    if (!p.pid) return "Port " + ((p.ports || [])[0] || "");
    if (p.group) return p.app || p.name;
    if (p.inside) return p.inside;
    return p.app || p.name;
}

/** The fewest words under it: its ports, CPU when it's working, memory, and whose it is when not yours.
 * @param {Proc} p */
export function sub(p) {
    if (!p.pid) return "Owner hidden";
    const parts = [];
    const ports = p.ports || [];
    if (ports.length) parts.push(ports.slice(0, 3).map(n => ":" + n).join(" ") + (ports.length > 3 ? " …" : ""));
    if (p.group) parts.push(p.group + " processes");
    else if (p.inside || (p.tabs || 0) > 1) parts.push(termName(p) + ((p.tabs || 0) > 1 ? " · " + p.tabs + " shells" : ""));
    if ((p.cpu || 0) >= 1) parts.push(Math.round(p.cpu || 0) + "% CPU");
    parts.push(bytes(fromMiB(p.memMB || 0)));
    if (!p.mine && p.user) parts.push(p.user);
    return parts.join(" · ");
}

/** @param {Proc} p */
function termName(p) {
    const n = norm(p.exe || p.name);
    return ({ kitty: "Kitty", ghostty: "Ghostty", alacritty: "Alacritty", foot: "Foot", wezterm: "WezTerm", weztermgui: "WezTerm", konsole: "Konsole" })[n] || p.app || p.name;
}

/** Names to look its icon up by, best first (the program in a terminal, the app, the binary, the process).
 * @param {Proc} p @returns {string[]} */
export function iconKeys(p) {
    const seen = /** @type {string[]} */ ([]);
    for (const k of [p.inside, p.app, p.exe, p.name]) {
        const s = String(k || "").replace(/-bin$/, "").trim();
        if (s.length > 1 && seen.indexOf(s) < 0 && !/^(python\d?|node|bun|sh|bash|zsh|fish|deno|java|perl|ruby)$/.test(s)) seen.push(s);
    }
    return seen;
}

/** A Phosphor mark when it has no app icon: a server, something in a terminal, the system's, else a process.
 * @param {Proc} p */
export function mark(p) {
    if ((p.ports || []).length || !p.pid) return "globe-simple";
    if (p.system) return "gear-six";
    if (p.term || p.inside || /^(zsh|bash|fish|sh|tmux.*|nvim|vim|ssh)$/.test(p.name)) return "terminal-window";
    return "cpu";
}

/** Whether an app entry an icon search found is really this process's (a fuzzy search finds "Node.js" for "node").
 * @param {string[]} entryKeys @param {string} key */
export function sameApp(entryKeys, key) {
    const k = norm(key);
    return k.length > 1 && entryKeys.some(e => e === k || (k.length >= 4 && (e.startsWith(k) || k.startsWith(e)) && e.length >= 4));
}

/** Yours first, then the system's: the order the helper already sorted each in.
 * @param {Proc[]} rows @returns {{ yours: Proc[], system: Proc[] }} */
export function split(rows) {
    /** @type {Proc[]} */
    const yours = [];
    /** @type {Proc[]} */
    const system = [];
    for (const p of rows) (p.system || !p.mine ? system : yours).push(p);
    return { yours, system };
}
