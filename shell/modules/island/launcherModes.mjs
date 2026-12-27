// @ts-check
import { isBangQuery } from "../../services/launcherSearch.mjs";
import { catalogVerb } from "../../services/launcherCatalog.mjs";
import { chordQuery } from "../../services/shortcutMeta.mjs";
import { askOf as skillAsk } from "../../services/skills.mjs";
import { withKeys } from "../../services/rowKeys.mjs";

/**
 * Launcher modes, their prefixes and how rows commit.
 *
 *   =  calculator    +  packages    !  processes and ports
 *   $  shell         :  emoji       ;  glyphs      >  every mode and action
 *   skill  the skills of your coding agents
 *
 * @typedef {"search" | "vault" | "calc" | "pkg" | "proc" | "emoji" | "glyph" | "modes" | "shell" | "skill"} ModeId
 * @typedef {{ id: ModeId, prefix: string, title: string, sub: string, glyph: string }} Mode
 * @typedef {"tap" | "hold" | "none"} CommitKind
 * @typedef {{ kind?: string, name?: string, focusable?: boolean, fixed?: boolean, items?: any[], end?: string, onDisk?: boolean, checked?: boolean, destructive?: boolean, pkg?: { installed?: boolean, aur?: boolean, flatpak?: boolean, app?: string } }} Row
 * @typedef {{ query: string, row?: Row | null, onDock?: boolean, tips?: boolean, textScale?: number, tape?: boolean, numbers?: boolean, held?: boolean, last?: boolean, opened?: string }} HintContext
 * @typedef {{ page: string, name: string, sub: string, also: string, glyph: string }} SettingsJump
 * @typedef {"emoji" | "symbols" | "glyphs"} PickerTab
 * @typedef {{ id: PickerTab, label: string, prefix: string }} PickerTabDef
 * @typedef {{ id: string, name: string, words: string }} PowerMode
 */

/** @type {Readonly<Record<ModeId, Mode>>} */
export const MODES = Object.freeze({
    search: { id: "search", prefix: "", title: "Search", sub: "Apps, windows, actions and files", glyph: "" },
    vault: { id: "vault", prefix: "pw ", title: "Bitwarden", sub: "Search logins", glyph: "key" },
    calc: { id: "calc", prefix: "= ", title: "Calculator", sub: "Math, units, currencies", glyph: "=" },
    emoji: { id: "emoji", prefix: ":", title: "Emoji", sub: "Emoji and symbols, by name or U+ code", glyph: "\u{f0785}" },
    glyph: { id: "glyph", prefix: ";", title: "Glyphs", sub: "Nerd Font symbols", glyph: "\u{f0f3c}" },
    proc: { id: "proc", prefix: "!", title: "Running", sub: "Stop an app, a server or a port (! 3000)", glyph: "\u{f0675}" },
    pkg: { id: "pkg", prefix: "+ ", title: "Packages", sub: "Search Arch, AUR and Flatpak (+ firefox)", glyph: "\u{f03d7}" },
    shell: { id: "shell", prefix: "$ ", title: "Shell", sub: "Run a command in a terminal ($ htop)", glyph: "$" },
    skill: { id: "skill", prefix: "skill ", title: "Skills", sub: "Find an agent’s skill and copy it (skill review)", glyph: "/" },
    modes: { id: "modes", prefix: ">", title: "Modes", sub: "Every mode and action", glyph: ">" }
});

/** @type {ReadonlyArray<ModeId>} */
export const PICKER = Object.freeze(["calc", "emoji", "glyph", "proc", "pkg", "shell", "skill"]);

/** @type {ReadonlyArray<PickerTabDef>} */
export const PICKER_TABS = Object.freeze([
    Object.freeze({ id: /** @type {PickerTab} */ ("emoji"), label: "Emoji", prefix: ":" }),
    Object.freeze({ id: /** @type {PickerTab} */ ("symbols"), label: "Symbols", prefix: ":" }),
    Object.freeze({ id: /** @type {PickerTab} */ ("glyphs"), label: "Glyphs", prefix: ";" })
]);

/** @type {ReadonlyArray<PowerMode>} */
export const POWER = Object.freeze([
    { id: "proc", name: "Stop an app or server", words: "kill process end quit force task pkill stop app server running" },
    { id: "port", name: "Free a port", words: "kill port free listening stop server" },
    { id: "calc", name: "Calculator", words: "calc calculator math calculate convert units currency" },
    { id: "emoji", name: "Emoji & symbols", words: "emoji emoticon smiley symbols symbol unicode picker" },
    { id: "glyph", name: "Nerd Font glyphs", words: "glyph glyphs nerd font icons" },
    { id: "shazam", name: "Shazam", words: "shazam identify song music track recognize" },
    { id: "shazam-history", name: "Shazam history", words: "shazam history songs identified" },
    { id: "phone", name: "Send to phone", words: "airdrop share phone iphone" },
    { id: "files", name: "Files (Shiori)", words: "shiori kura" }
]);

/** @param {string} query @returns {string[]} */
export function powerHits(query) {
    const words = String(query || "").trim().toLowerCase().split(/\s+/).filter(w => w);
    if (!words.length || words.join("").length < 3) return [];
    return POWER.filter(p => {
        const hay = p.words.split(" ");
        return words.every(w => hay.some(h => h.startsWith(w)));
    }).map(p => p.id);
}

/** @param {string} query @param {string} [chosen] @returns {PickerTab | ""} */
export function pickerTabOf(query, chosen) {
    const mode = modeOf(query);
    if (mode === "glyph") return "glyphs";
    if (mode !== "emoji") return "";
    return chosen === "symbols" ? "symbols" : "emoji";
}

/** @param {string} query @param {string} tab @returns {string} */
export function switchPicker(query, tab) {
    const def = PICKER_TABS.find(t => t.id === tab) || PICKER_TABS[0];
    const mode = modeOf(query);
    const body = mode === "emoji" || mode === "glyph" ? bodyOf(query) : "";
    return def.prefix + body;
}

/** @param {string} tab @param {number} by @returns {PickerTab} */
export function stepPicker(tab, by) {
    const n = PICKER_TABS.length;
    const at = Math.max(0, PICKER_TABS.findIndex(t => t.id === tab));
    return PICKER_TABS[((at + by) % n + n) % n].id;
}

/** @param {string} ch @returns {boolean} */
export function isNerdGlyph(ch) {
    const cp = String(ch || "").codePointAt(0) || 0;
    return (cp >= 0xe000 && cp <= 0xf8ff) || cp >= 0xf0000;
}

/** @param {{ ch: string, symbol?: boolean }} pick @returns {PickerTab} */
export function tabOfPick(pick) {
    if (isNerdGlyph(pick.ch)) return "glyphs";
    return pick.symbol ? "symbols" : "emoji";
}

/** @type {Readonly<Record<string, string>>} */
export const VERBS = Object.freeze({
    bind: "Run", todoAdd: "Add", todoRetry: "Read again", todoDone: "Complete", todoReopen: "Reopen", todoSwitch: "Show",
    vault: "Copy", vaultUnlock: "Unlock", vaultRetry: "Read again", task: "Return", setting: "Open", agentModel: "Start",
    findpkg: "Search", skill: "Copy", app: "Open", window: "Switch to", action: "Run", calc: "Copy", mode: "Use",
    emoji: "Type", glyph: "Type", symbol: "Type", file: "Open", kura: "Open", kuraAll: "Open", web: "Search", timer: "Start", pkg: "Install", shell: "Run"
});

/** @type {ReadonlyArray<SettingsJump>} */
export const SETTINGS_JUMPS = Object.freeze([
    { page: "displays", name: "Display settings", sub: "Scale, resolution and refresh rate", also: "displays monitors screens hz", glyph: "monitor" },
    { page: "power", name: "Idle & power settings", sub: "Dim, lock, sleep and power mode", also: "idle sleep suspend battery lock", glyph: "power" },
    { page: "saver", name: "Screensaver settings", sub: "What shows while you're away", also: "screensaver saver", glyph: "monitor-play" },
    { page: "appearance", name: "Appearance settings", sub: "Typeface and text", also: "font typography look", glyph: "palette" },
    { page: "keyboard", name: "Keyboard settings", sub: "Layouts, input method and function keys", also: "layout language ime typing", glyph: "keyboard" },
    { page: "shortcuts", name: "Shortcut settings", sub: "Change or reset a shortcut", also: "shortcuts keybinds hotkeys rebind", glyph: "command" },
    { page: "notifs", name: "Notification settings", sub: "Where toasts appear and what's kept", also: "notifications toasts alerts", glyph: "bell" },
    { page: "updates", name: "Update settings", sub: "Checks for Arch, the AUR and Flatpak", also: "updates software upgrade", glyph: "arrow-circle-up" }
]);

/** @param {string} query @returns {SettingsJump[]} */
export function settingsJumps(query) {
    const words = String(query || "").trim().toLowerCase().split(/\s+/).filter(w => w);
    return SETTINGS_JUMPS.filter(j => {
        const hay = (j.name + " " + j.sub + " " + j.also).toLowerCase();
        return words.every(w => hay.includes(w));
    });
}

const PROC_WORDS = /^\s*(?:kill(?:all)?|pkill|force[ -]?quit)\s+(?:port\s+)?(\S.*)$/i;
const PORT_WORDS = /^\s*(?:free\s+)?port\s+(:?\d{1,5})\s*$/i;

/** @param {string} query @returns {string | null} */
export function procWords(query) {
    const m = PROC_WORDS.exec(query) || PORT_WORDS.exec(query);
    return m ? m[1] : null;
}

/** @param {string} query @returns {ModeId} */
export function modeOf(query) {
    const q = String(query || "");
    if (q.startsWith(MODES.vault.prefix)) return "vault";
    if (/^\s*=/.test(q)) return "calc";
    if (/^\s*\+/.test(q)) return "pkg";
    if (/^\s*\$(?:\s|$)/.test(q)) return "shell";
    if ((/^\s*!/.test(q) && !isBangQuery(q)) || procWords(q) !== null) return "proc";
    if (q.startsWith(">")) return "modes";
    if (q.startsWith(":")) return "emoji";
    if (q.startsWith(";")) return "glyph";
    if (skillAsk(q) !== null) return "skill";
    return "search";
}

/** @param {string} query @returns {boolean} */
export function isChord(query) {
    const q = String(query || "").trim();
    return (/\s/.test(q) && chordQuery(q) !== "") || (q.includes("+") && /^(?:super|cmd|win|ctrl|alt|shift)\s*\+/i.test(q));
}

/** @param {string} query @returns {string} */
export function bodyOf(query) {
    const q = String(query || "");
    switch (modeOf(q)) {
    case "vault": return q.slice(MODES.vault.prefix.length);
    case "calc": return q.replace(/^\s*=\s*/, "");
    case "pkg": return q.replace(/^\s*\+\s*/, "");
    case "shell": return q.replace(/^\s*\$\s*/, "");
    case "proc": return /^\s*!/.test(q) ? q.replace(/^\s*!\s*/, "") : procWords(q) || "";
    case "skill": return skillAsk(q) || "";
    case "modes": case "emoji": case "glyph": return q.slice(1);
    default: return q;
    }
}

/** @param {string} query @returns {boolean} */
export function searchesFiles(query) {
    return modeOf(query) === "search" && String(query || "").trim().length >= 3;
}

export const GUARDED = "Quit Hyprland";

/** @param {Row | null | undefined} row @returns {CommitKind} */
export function commitOf(row) {
    if (!row || !row.kind) return "none";
    if (row.kind === "pkg") return row.pkg && row.pkg.installed && !row.pkg.app ? "hold" : "tap";
    if (row.kind === "catalog") return row.checked ? "none" : row.destructive ? "hold" : "tap";
    if (row.kind === "header" || row.kind === "tips") return "none";
    return row.kind === "bind" && row.name === GUARDED ? "hold" : "tap";
}

/** @param {Row | null | undefined} row */
export function removable(row) {
    return !!row && row.kind === "pkg" && !!row.pkg && !!row.pkg.installed && !!row.pkg.app;
}

/** @param {Row | null | undefined} row @returns {string} */
export function verbOf(row) {
    if (!row || !row.kind) return "";
    if (row.kind === "pkg") return row.pkg && row.pkg.installed ? (row.pkg.app ? "Open" : "Remove") : row.pkg && row.pkg.aur ? "Review" : "Install";
    if (row.kind === "catalog") return catalogVerb(/** @type {any} */ (row));
    if (row.kind === "projectForget") return "Forget";
    if (row.kind === "projectStart") return "Open";
    if (row.kind === "worktree") return row.focusable ? "Focus" : "Open";
    if (row.kind === "kura" && !row.onDisk) return "Show";
    if (row.kind === "bind") return row.fixed ? "Show" : row.name === GUARDED ? "Quit" : "Run";
    return VERBS[row.kind] || "";
}

const VAULT_COPIES = Object.freeze({
    enter: { key: "↵", label: "Password", field: "password" },
    alt: { key: "Alt+↵", label: "Username", field: "username" },
    ctrl: { key: "Ctrl+↵", label: "Code", field: "totp" }
});

export function vaultField(ctrl = false, alt = false) {
    return VAULT_COPIES[ctrl ? "ctrl" : alt ? "alt" : "enter"].field;
}

/** @param {HintContext} ctx @returns {string[][]} */
export function hints(ctx) {
    const esc = ["esc", ctx.query !== "" ? "Clear" : "Close"];
    const row = ctx.row || null;
    const kind = row && row.kind;
    const big = (ctx.textScale || 1) >= 1.5;
    if (ctx.held) return [["1–9", "Open that one"], esc];
    if (kind === "worktree") return [["↵", verbOf(row)], ["Ctrl+↵", "Project"], esc];
    if (kind === "projectForget" || kind === "projectStart") return [["↑↓", "Choose"], ["↵", verbOf(row)], ["esc", "Back"]];
    if (kind && kind.startsWith("todo")) return [["↵", verbOf(row)], ["↑↓", "Choose"], ["esc", "Clear"]];
    if (!kind && /^\s*todos?\b/i.test(ctx.query)) return [esc];
    if (kind === "vault") return Object.values(VAULT_COPIES).map(action => [action.key, action.label]);
    if (kind === "vaultUnlock") return [["↵", "Unlock"], esc];
    if (kind === "vaultRetry") return [["↵", "Read again"], esc];
    if (modeOf(ctx.query) === "vault") return [esc];
    if (kind === "file") return [["↵", "Open"], ["Ctrl+↵", "Folder"], ["Alt+↵", "Copy path"], esc];
    if (kind === "kura" && row && row.onDisk) return [["↵", "Open"], ["Ctrl+↵", "Folder"], ["Alt+↵", "Copy path"]].concat(big ? [] : [esc]);
    if (kind === "kura") return [["↵", "Show in Files"], ["Alt+↵", "Copy text"], esc];
    if (ctx.onDock) return [["←→", "App"], ["↵", "Open"], ["Alt+1–" + (row?.items?.length || 8), "Open one"], esc];
    const mode = modeOf(ctx.query);
    if (mode === "shell") return [["↵", "Run in terminal"], esc];
    if (mode === "skill" && !kind) return [esc];
    if (mode === "proc") return [["↑↓", "Choose"], ctx.opened === "hold" ? ["Hold ↵", "Stop"] : ["↵", ctx.opened === "press" ? "Stop" : "Open"], ["esc", ctx.opened ? "Back" : "Clear"]];
    if (mode === "pkg" && removable(row)) return [["↵", "Open"], ["Hold Ctrl+↵", "Remove"]].concat(big ? [] : [esc]);
    if (mode === "pkg" && kind === "pkg") return [commitOf(row) === "hold" ? ["Hold ↵", verbOf(row)] : ["↵", verbOf(row)], esc];
    if (mode === "calc" && kind === "calc") return [["↵", "Copy"], ["Ctrl+↵", "Pin"]].concat(ctx.tape ? [["↑", "Recall"]] : []).concat(big ? [] : [esc]);
    if (ctx.tips) return [["Tab", "Try one"], ["↵", "Fill in"], esc];
    if (mode === "emoji" || mode === "glyph") return [["↑↓", "Choose"], ["↵", "Type"], ["Tab", "Next tab"]].concat(big ? [] : [esc]);
    const more = big ? [] : (ctx.last ? [["Ctrl+R", "Repeat"]] : []).concat(ctx.numbers ? [["Alt+1–9", verbOf(row) || "Open"]] : [], ctx.numbers && kind === "app" ? [["Ctrl+1–9", "Workspace"]] : []);
    if (commitOf(row) === "hold") return [["↑↓", "Choose"], ["Hold ↵", verbOf(row)], esc];
    return [["↑↓", "Choose"], ["↵", verbOf(row) || "Open"], esc].concat(more);
}

/** @param {any} row @returns {boolean} */
function picks(row) {
    return !!row && row.kind !== "header" && row.kind !== "tips";
}

/** @param {{ rows: any[], current: number, dockSel?: number, tipSel?: number, empty?: string }} ctx @returns {string} */
export function spokenOf(ctx) {
    const rows = ctx.rows || [];
    const row = rows[ctx.current];
    if (picks(row)) {
        if (row.kind === "dock") {
            const items = row.items || [];
            const at = Math.max(0, Math.min(ctx.dockSel || 0, items.length - 1));
            return items[at] ? items[at].name + (items[at].pinned ? ", pinned app " : ", frequent app ") + (at + 1) + " of " + items.length : "";
        }
        const choices = rows.filter(picks);
        const verb = verbOf(row).toLowerCase();
        const how = row.kind === "vault" ? "Enter for password, Alt Enter for username, Control Enter for code"
            : removable(row) ? "Enter to open, hold Control Enter to remove"
            : row.kind === "mode" && row.prefix && row.prefix.trim() !== ">" ? "or type " + row.prefix.trim()
            : commitOf(row) === "hold" && verb ? "hold Enter to " + verb
            : row.kind?.startsWith("todo") && verb ? "Enter to " + verb : "";
        return [row.name, row.sub, how, (choices.indexOf(row) + 1) + " of " + choices.length].filter(Boolean).join(", ");
    }
    const tips = rows.find(r => r.kind === "tips" && !r.note) || null;
    const tried = tips && tips.tips ? tips.tips : [];
    const tipSel = ctx.tipSel === undefined ? -1 : ctx.tipSel;
    if (tipSel >= 0 && tried[tipSel]) return "Try " + tried[tipSel];
    if (ctx.empty) return ctx.empty;
    if (!tips) return "";
    return [tips.sub, tried.length ? "try " + tried.join(", ") : ""].filter(Boolean).join(", ");
}

export function commandMatch(query = "", name = "", sub = "", aliases = "") {
    const text = [name, sub, aliases].join(" ").toLowerCase();
    return query.trim().toLowerCase().split(/\s+/).every(word => text.includes(word));
}

/** @param {{status: string, entries?: {id: string, name: string, user: string, folder: string}[]} | null} snapshot */
export function vaultRows(snapshot, query = "", blocked = true) {
    if (blocked || modeOf(query) !== "vault") return [];
    const status = snapshot && snapshot.status;
    if (status === "locked") return [{ kind: "vaultUnlock", name: "Unlock Bitwarden", sub: "Continue in the password prompt", mark: "lock-simple" }];
    if (snapshot && status === "ready" && Array.isArray(snapshot.entries)) {
        if (!snapshot.entries.length) return [{ kind: "tips", name: "", sub: "Add a login in Bitwarden to see it here", tips: [] }];
        const needle = bodyOf(query);
        const singleLine = (text = "") => text.replace(/[\x00-\x1f\x7f\u2028-\u202e\u2066-\u2069]+/g, " ");
        return snapshot.entries.filter(e => commandMatch(needle, e.name, e.user, e.folder))
            .map(e => ({ kind: "vault", id: e.id, name: singleLine(e.name) || "Untitled login",
                sub: [e.user, e.folder].filter(Boolean).map(t => singleLine(t)).join(" · "), mark: "key" }));
    }
    const sub = !snapshot || status === "loading" ? "Opening Bitwarden…"
        : status === "copying" ? "Copying to the clipboard…"
        : status === "missing" ? "Install the Bitwarden client. See the launcher guide."
        : status === "setup" ? "Sign in to Bitwarden. See the launcher guide."
        : "";
    if (!sub) return [{ kind: "vaultRetry", name: status === "failed" ? "Couldn’t copy that field" : "Couldn’t read Bitwarden",
        sub: "Reload logins", mark: "arrow-clockwise" }];
    return [{ kind: "tips", name: "", sub, tips: [] }];
}

export function agentModels(raw = "") {
    const seen = new Set();
    const rows = [];
    let data;
    try { data = JSON.parse(raw); } catch (e) { return []; }
    if (!data || !Array.isArray(data.families)) return [];
    for (const family of data.families) {
        if (!family || !Array.isArray(family.variants)) continue;
        for (const v of family.variants) {
            const id = v && v.model_uid;
            if (typeof id !== "string" || !/^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$/.test(id) || seen.has(id)) continue;
            seen.add(id);
            const name = typeof v.label === "string" && v.label.trim() ? v.label.trim().slice(0, 96) : id;
            const size = Number.isSafeInteger(v.max_context_tokens) && v.max_context_tokens >= 1000
                ? Math.floor(v.max_context_tokens / 1000) + "k context" : "";
            rows.push({ kind: "agentModel", id, name, sub: ["Devin CLI", size, "New session"].filter(Boolean).join(" · "), glyph: "\u{f06a9}" });
        }
    }
    return rows;
}

/**
 * A stable key for a launcher row, so a list keeps its rows (and their icons)
 * while the query changes instead of making them again.
 * @param {any} r
 * @returns {string}
 */
export function rowKeyOf(r) {
    if (!r) return "none";
    const k = String(r.kind || "row");
    const id = k === "header" ? r.name
        : k === "app" ? r.entry && r.entry.id
        : k === "window" ? r.toplevel && r.toplevel.address
        : k === "todoDone" || k === "todoReopen" ? r.key
        : k === "task" ? r.key || r.name
        : k === "action" ? r.action && (r.action.was || r.action.name)
        : k === "kura" ? r.hit && r.hit.id
        : k === "file" ? r.path
        : k === "calc" || k === "dock" || k === "shell" || k === "kuraAll" ? ""
        : k === "tips" ? r.name
        : k === "web" ? r.url
        : k === "pkg" ? r.pkg && ((r.pkg.flatpak ? "flatpak:" + r.pkg.id : r.pkg.aur ? "aur:" : "") + r.pkg.name)
        : k === "emoji" || k === "glyph" || k === "symbol" ? r.ch
        : k === "setting" ? r.page
        : k === "bind" ? r.aid
        : k === "mode" ? r.prefix
        : k === "ext" ? r.ext && (r.ext.id || r.ext.url || r.ext.title)
        : k === "agentModel" || k === "vault" ? r.id
        : k === "skill" ? r.skill && r.skill.name
        : k === "catalog" ? r.id
        : r.name;
    return id === "" ? k : k + ":" + String(id === undefined || id === null ? r.name || "" : id);
}

/**
 * The rows with a unique `rowKey` each; a repeated key gets a count.
 * @param {any[]} rows
 * @returns {any[]}
 */
export function keyRows(rows) {
    return withKeys(rows, rowKeyOf);
}

/** @param {any} r @returns {string} */
function slotOf(r) {
    if (!r || r.kind === "kura" || commitOf(r) === "hold") return rowKeyOf(r);
    return r.kind === "header" || r.kind === "tips" || r.kind === "dock" ? r.kind : r.card ? "card" : "row";
}

/** @param {any[]} rows @returns {any[]} */
export function slotRows(rows) {
    return withKeys(rows, slotOf);
}

/** @param {string} q @param {any[]} rows @returns {any} */
export function topHit(q, rows) {
    let top = null, exact = false;
    for (const row of rows) {
        const match = (row.kind === "app" || row.kind === "action") && row.name.toLowerCase() === q;
        if (!top || (match !== exact ? match : row.rank > top.rank)) {
            top = row;
            exact = match;
        }
    }
    return top;
}

/** @param {any[]} apps @param {string[]} pins @param {(id:string)=>number} score */
export function topApps(apps, pins, score) {
    const positions = new Map(Array.from(new Set(pins)).map((id,i) => [id, i]));
    const seen = new Set();
    return apps.map(e => ({e, pin: positions.get(e.id) ?? -1, f: score(e.id)}))
        .filter(x => {
            if (!x.e.id || seen.has(x.e.id) || (x.pin < 0 && x.f <= 0)) return false;
            seen.add(x.e.id);
            return true;
        })
        .sort((a,b) => (a.pin < 0 ? 8 : a.pin) - (b.pin < 0 ? 8 : b.pin)
            || b.f - a.f || a.e.name.localeCompare(b.e.name) || a.e.id.localeCompare(b.e.id))
        .slice(0, 8)
        .map(({e, pin}) => ({kind:"app", entry:e, name:e.name, pinned:pin >= 0,
            sub:pin >= 0 ? "Pinned" : e.genericName || e.comment || "", icon:e.icon}));
}
