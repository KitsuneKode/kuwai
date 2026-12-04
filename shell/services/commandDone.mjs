// @ts-check

/** @typedef {{ window: number, pid: number, socket: string, status: number, seconds: number, command: string, at: number }} Finish */
/** @typedef {{ kind: string, glyph: string, label: string, value: string, tone: string, valueTone: string, spoken: string, failed: boolean, count: number, at: number }} CommandMoment */

export const LABEL_MAX = 24;
export const COMMAND_MAX = 2000;
export const SHOW_MS = 4500;
export const FAILED_MS = 6500;
export const GATHER_MAX = 99;

const WRAPPERS = new Set(["sudo", "doas", "time", "nice", "ionice", "nohup", "command", "exec", "builtin", "env", "caffeinate", "systemd-inhibit", "chrt", "taskset", "stdbuf", "unbuffer"]);
const SUBCOMMANDS = new Set(["bun", "bunx", "npm", "npx", "pnpm", "yarn", "deno", "node", "cargo", "go", "git", "docker", "podman", "kubectl", "make", "just", "uv", "uvx", "pip", "poetry", "mix", "gradle", "mvn", "dotnet", "swift", "zig", "nix", "pacman", "yay", "paru", "rsync", "terraform", "helm", "flutter", "dart", "rake", "bundle", "composer", "php", "ruby", "python", "python3", "sleep", "kuwai", "ninja", "meson", "cmake", "tox", "nox", "hatch", "turbo", "nx", "vite", "tsc", "jest", "vitest", "playwright"]);

/** @param {unknown} v @returns {string} */
function text(v) {
    return String(v === undefined || v === null ? "" : v);
}

/** @param {string} s @returns {string} */
export function plain(s) {
    return text(s).replace(/[\u0000-\u001f\u007f-\u009f\u200b-\u200f\u2028-\u202e\u2066-\u2069]+/g, " ").replace(/\s+/g, " ").trim();
}

/** @param {string} s @param {number} max @returns {string} */
export function elide(s, max) {
    const chars = Array.from(s);
    if (chars.length <= max) return s;
    return chars.slice(0, Math.max(1, max - 1)).join("").replace(/\s+$/, "") + "…";
}

/** @param {string} line @returns {string[]} */
export function words(line) {
    const out = [];
    let cur = "", quote = "", started = false;
    for (const ch of line) {
        if (quote) {
            if (ch === quote) quote = "";
            else cur += ch;
            continue;
        }
        if (ch === "'" || ch === '"') { quote = ch; started = true; continue; }
        if (/\s/.test(ch)) {
            if (started) out.push(cur);
            cur = ""; started = false;
            continue;
        }
        if (ch === ";" || ch === "|" || ch === "&" || ch === "(" || ch === ")") {
            if (started) out.push(cur);
            out.push(ch);
            cur = ""; started = false;
            continue;
        }
        cur += ch;
        started = true;
    }
    if (started) out.push(cur);
    return out;
}

/** @param {string} w @returns {string} */
function base(w) {
    const parts = w.split("/").filter(x => x);
    return parts.length ? parts[parts.length - 1] : w;
}

/** @param {string} w @returns {boolean} */
function argLike(w) {
    return w === "" || w.startsWith("-") || w.includes("/") || w.includes("=") || /^[;|&()]$/.test(w);
}

/**
 * The few words that say what ran: "bun test ./tests --watch" → "bun test",
 * "FOO=1 sudo -E make -j8 all" → "make", "python -m pytest -q" → "pytest".
 * @param {string} line
 * @returns {string}
 */
export function shortCommand(line) {
    const all = words(plain(line));
    let i = 0;
    while (i < all.length && (/^[A-Za-z_][A-Za-z0-9_]*=/.test(all[i]) || all[i] === "(")) i++;
    while (i < all.length && WRAPPERS.has(base(all[i]))) {
        i++;
        while (i < all.length && (all[i].startsWith("-") || /^[A-Za-z_][A-Za-z0-9_]*=/.test(all[i]) || /^\d+$/.test(all[i]))) i++;
    }
    if (i >= all.length) return elide(plain(line), LABEL_MAX);
    const prog = base(all[i]);
    const next = all[i + 1] || "";
    if (/^python[0-9.]*$/.test(prog) && next === "-m" && all[i + 2] && !argLike(all[i + 2])) return elide(all[i + 2], LABEL_MAX);
    const out = SUBCOMMANDS.has(prog) && !argLike(next) ? prog + " " + base(next) : prog;
    return elide(out, LABEL_MAX);
}

/** @param {number} seconds @returns {string} */
export function duration(seconds) {
    const s = Math.max(0, Math.round(Number(seconds) || 0));
    if (s < 60) return s + " s";
    if (s < 600) { const m = Math.floor(s / 60), r = s % 60; return m + " min" + (r ? " " + r + " s" : ""); }
    if (s < 3600) return Math.round(s / 60) + " min";
    const h = Math.floor(s / 3600), m = Math.round((s % 3600) / 60);
    return h + " h" + (m ? " " + m + " min" : "");
}

/** @param {number} seconds @returns {string} */
export function spokenDuration(seconds) {
    return duration(seconds).replace(/(\d+) h\b/g, (_, n) => n + (n === "1" ? " hour" : " hours"))
        .replace(/(\d+) min\b/g, (_, n) => n + (n === "1" ? " minute" : " minutes"))
        .replace(/(\d+) s\b/g, (_, n) => n + (n === "1" ? " second" : " seconds"));
}

/** @param {unknown} v @returns {number} */
function int(v) {
    const n = typeof v === "number" ? v : /^-?\d+$/.test(text(v).trim()) ? Number(text(v).trim()) : NaN;
    return Number.isSafeInteger(n) ? n : NaN;
}

/**
 * What a kitty pane sent (bin/kuwai-command-done), checked: null when it isn't one.
 * @param {string} json
 * @param {number} now  epoch ms
 * @returns {Finish | null}
 */
export function parseFinish(json, now) {
    let d;
    try { d = JSON.parse(text(json)); } catch (e) { return null; }
    if (!d || typeof d !== "object" || Array.isArray(d)) return null;
    const window = int(d.window), pid = int(d.pid), status = int(d.status);
    const seconds = Number(d.seconds);
    if (!(window > 0) || !(pid > 1) || Number.isNaN(status)) return null;
    if (!Number.isFinite(seconds) || seconds < 0 || seconds > 1e7) return null;
    const socket = text(d.socket);
    if (socket && !/^unix:[^\s\u0000]{1,400}$/.test(socket)) return null;
    const command = Array.from(plain(d.command)).slice(0, COMMAND_MAX).join("");
    return { window, pid, socket, status, seconds, command, at: now };
}

/**
 * Whether the notch says it: on (afterSeconds > 0) and it ran that long.
 * @param {Finish | null} f
 * @param {number} afterSeconds  Settings.commandDoneAfter; 0 is off
 * @param {{ away?: boolean }} [ctx]
 * @returns {boolean}
 */
export function worthShowing(f, afterSeconds, ctx) {
    if (!f || !(afterSeconds > 0)) return false;
    if (ctx && ctx.away) return false;
    return f.seconds >= afterSeconds;
}

/**
 * The finishes one moment speaks for: a new one joins those already showing
 * or waiting to show; otherwise it starts over.
 * @param {Finish[]} recent
 * @param {Finish} f
 * @param {boolean} pending  a command moment is showing or queued
 * @returns {Finish[]}
 */
export function gather(recent, f, pending) {
    const kept = pending ? (recent || []).filter(r => !(r.window === f.window && r.pid === f.pid)) : [];
    return kept.concat([f]).slice(-GATHER_MAX);
}

/**
 * The one a tap goes to: the newest that failed, else the newest.
 * @param {Finish[]} recent
 * @returns {Finish | null}
 */
export function target(recent) {
    const all = recent || [];
    for (let i = all.length - 1; i >= 0; i--) if (all[i].status !== 0) return all[i];
    return all.length ? all[all.length - 1] : null;
}

/**
 * The notch's moment for them: one ("✓ bun test  1 min 12 s"), or many ("✗ 3 finished  1 failed").
 * @param {Finish[]} recent
 * @returns {CommandMoment | null}
 */
export function momentFor(recent) {
    const all = recent || [];
    if (!all.length) return null;
    const failed = all.filter(r => r.status !== 0).length;
    const last = all[all.length - 1];
    if (all.length === 1) {
        const what = shortCommand(last.command) || "Command";
        const ok = last.status === 0;
        return {
            kind: "command", glyph: ok ? "check-circle" : "x-circle", label: what, value: duration(last.seconds),
            tone: ok ? "done" : "error", valueTone: "secondary",
            spoken: what + (ok ? " finished after " : " failed after ") + spokenDuration(last.seconds),
            failed: !ok, count: 1, at: last.at
        };
    }
    const n = all.length;
    return {
        kind: "command", glyph: failed ? "x-circle" : "check-circle", label: n + " finished",
        value: failed ? failed + " failed" : "", tone: failed ? "error" : "done", valueTone: failed ? "error" : "secondary",
        spoken: n + " commands finished" + (failed ? ", " + failed + " failed" : ""),
        failed: failed > 0, count: n, at: last.at
    };
}

/** @param {CommandMoment | null} m @returns {number} */
export function showFor(m) {
    return m && m.failed ? FAILED_MS : SHOW_MS;
}
