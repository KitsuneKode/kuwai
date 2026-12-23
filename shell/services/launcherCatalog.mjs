// @ts-check
import { safeLink } from "./links.mjs";

/**
 * @typedef {"Install" | "Remove" | "Set up" | "Update"} CatalogGroup
 * @typedef {{
 *   pacman?: boolean,
 *   flatpak?: boolean,
 *   aur?: boolean,
 *   multilib?: boolean,
 *   release?: boolean,
 *   notPlatform?: string,
 *   platform?: string,
 *   bin?: string | string[],
 *   pkg?: string,
 *   installed?: boolean
 * }} WhenSpec
 * @typedef {{ pkg?: string, flatpak?: string, bin?: string, flag?: string }} DoneSpec
 * @typedef {{
 *   type: "pkg-add" | "pkg-remove" | "aur-add" | "flatpak-add" | "flatpak-remove" | "panel" | "kuwai" | "terminal-kuwai" | "run" | "url",
 *   pkg?: string,
 *   ref?: string,
 *   id?: string,
 *   panel?: string,
 *   args?: string[],
 *   argv?: string[],
 *   url?: string
 * }} CatalogAction
 * @typedef {{
 *   id: string,
 *   group: CatalogGroup,
 *   title?: string,
 *   name: string,
 *   sub: string,
 *   also: string,
 *   icon: string,
 *   when: WhenSpec,
 *   done: DoneSpec,
 *   action: CatalogAction,
 *   removable: boolean,
 *   user: boolean
 * }} CatalogItem
 * @typedef {{
 *   platform?: string,
 *   pacman?: boolean,
 *   flatpak?: boolean,
 *   aur?: boolean,
 *   multilib?: boolean,
 *   release?: boolean,
 *   pkgs?: string[],
 *   flatpaks?: string[],
 *   bins?: Record<string, boolean>,
 *   flags?: Record<string, boolean>
 * }} MachineState
 * @typedef {{
 *   kind: "catalog",
 *   id: string,
 *   group: CatalogGroup,
 *   name: string,
 *   sub: string,
 *   also: string,
 *   mark: string,
 *   checked: boolean,
 *   destructive: boolean,
 *   action: CatalogAction,
 *   user: boolean,
 *   title: string
 * }} CatalogRow
 */

/** @type {ReadonlyArray<CatalogGroup>} */
export const GROUPS = Object.freeze(["Install", "Remove", "Set up", "Update"]);

const PKG_RE = /^[a-z0-9@._+-]{1,100}$/;
const FLATPAK_ID_RE = /^[A-Za-z][A-Za-z0-9_-]*(?:\.[A-Za-z0-9_-]+){2,}$/;
const FLATPAK_REF_RE = /^(?:(user|system):)?(?:([A-Za-z0-9][A-Za-z0-9_.-]{0,39}):)?([A-Za-z][A-Za-z0-9_-]*(?:\.[A-Za-z0-9_-]+){2,})$/;
const PANEL_RE = /^[a-z][a-z0-9-]{0,39}$/;
const ARG_RE = /^[^\x00\r\n]{1,256}$/;

const ROOT_BINS = new Set(["sudo", "pkexec", "doas", "su", "run0", "gksudo", "kdesudo", "machinectl", "systemd-run"]);
const SHELL_BINS = new Set(["sh", "bash", "zsh", "dash", "fish", "ksh", "ash"]);
const ROOT_KUWAI_CMDS = new Set(["auth", "greeter", "system", "setup"]);

/** @param {string} s */
function baseName(s) {
    const clean = String(s || "").trim();
    const slash = clean.lastIndexOf("/");
    return (slash >= 0 ? clean.slice(slash + 1) : clean).toLowerCase();
}

/** @param {unknown} argv @param {boolean} isUser @returns {string[] | null} */
function cleanArgv(argv, isUser) {
    if (!Array.isArray(argv) || !argv.length || argv.length > 32) return null;
    const out = [];
    for (const part of argv) {
        if (typeof part !== "string" || !ARG_RE.test(part)) return null;
        out.push(part);
    }
    const head = baseName(out[0]);
    if (!head || ROOT_BINS.has(head)) return null;
    if (isUser) {
        if (out.some(a => ROOT_BINS.has(baseName(a)))) return null;
        if (SHELL_BINS.has(head) && out.includes("-c")) return null;
        if (head === "kuwai" || head === "kuwai-ctl" || head === "kuwai-setup" || head === "kuwai-update-root") {
            const sub = (out[1] || "").toLowerCase();
            if (head === "kuwai-setup" || head === "kuwai-update-root" || ROOT_KUWAI_CMDS.has(sub)) return null;
            if (sub === "update" && (out[2] || "").toLowerCase() === "install-helper") return null;
        }
        if (out.some(a => a.startsWith("/usr/local/lib/kuwai/"))) return null;
    }
    return out;
}

/** @param {unknown} raw @param {boolean} isUser @returns {CatalogAction | null} */
function cleanAction(raw, isUser) {
    if (!raw || typeof raw !== "object") return null;
    const a = /** @type {Record<string, unknown>} */ (raw);
    const type = String(a.type || "");
    if (a.root === true) return null;
    if (type === "pkg-add" || type === "pkg-remove" || type === "aur-add") {
        const pkg = String(a.pkg || "");
        if (!PKG_RE.test(pkg)) return null;
        if (isUser) return null;
        return { type, pkg };
    }
    if (type === "flatpak-add") {
        const ref = String(a.ref || "");
        const m = FLATPAK_REF_RE.exec(ref);
        if (!m) return null;
        if (isUser && m[1] === "system") return null;
        const normalized = isUser ? "user:" + (m[2] || "flathub") + ":" + m[3] : ref;
        return { type, ref: normalized, id: m[3] };
    }
    if (type === "flatpak-remove") {
        const id = String(a.id || "");
        if (!FLATPAK_ID_RE.test(id)) return null;
        return { type, id: isUser ? "user:" + id : id };
    }
    if (type === "panel") {
        const panel = String(a.panel || "");
        return PANEL_RE.test(panel) ? { type, panel } : null;
    }
    if (type === "kuwai" || type === "terminal-kuwai") {
        const args = cleanArgv(a.args, isUser);
        if (!args) return null;
        if (isUser) {
            const sub = (args[0] || "").toLowerCase();
            if (ROOT_KUWAI_CMDS.has(sub)) return null;
            if (sub === "update" && (args[1] || "").toLowerCase() === "install-helper") return null;
        }
        return { type, args };
    }
    if (type === "run") {
        const argv = cleanArgv(a.argv, isUser);
        return argv ? { type, argv } : null;
    }
    if (type === "url") {
        const url = String(a.url || "");
        return safeLink(url) ? { type, url } : null;
    }
    return null;
}

/** @param {string} text @param {boolean} [isUser] @returns {CatalogItem[]} */
export function parseCatalog(text, isUser = false) {
    if (!text || !text.trim()) return [];
    let parsed;
    try {
        parsed = JSON.parse(text);
    } catch (e) {
        return [];
    }
    const rawItems = Array.isArray(parsed) ? parsed : (parsed && Array.isArray(parsed.items) ? parsed.items : []);
    /** @type {CatalogItem[]} */
    const out = [];
    const seen = new Set();
    for (const entry of rawItems) {
        if (!entry || typeof entry !== "object") continue;
        const e = /** @type {Record<string, unknown>} */ (entry);
        if (e.root === true) continue;
        const group = /** @type {CatalogGroup} */ (String(e.group || ""));
        if (!GROUPS.includes(group)) continue;
        const name = String(e.name || "").trim();
        const id = String(e.id || name.toLowerCase().replace(/[^a-z0-9]+/g, "-")).trim();
        if (!name || !id || seen.has(id)) continue;
        const action = cleanAction(e.action, isUser);
        if (!action) continue;
        seen.add(id);
        out.push({
            id,
            group,
            title: typeof e.title === "string" && e.title.trim() ? e.title.trim() : name.replace(/^(?:Install|Remove|Set up|Update)\s+/i, ""),
            name,
            sub: typeof e.sub === "string" ? e.sub.trim() : "",
            also: typeof e.also === "string" ? e.also.trim() : "",
            icon: typeof e.icon === "string" && e.icon.trim() ? e.icon.trim() : defaultIcon(group),
            when: e.when && typeof e.when === "object" ? /** @type {WhenSpec} */ (e.when) : {},
            done: e.done && typeof e.done === "object" ? /** @type {DoneSpec} */ (e.done) : {},
            action,
            removable: e.removable === true && !isUser,
            user: !!isUser
        });
    }
    return out;
}

/** @param {CatalogGroup} group */
function defaultIcon(group) {
    if (group === "Install") return "package";
    if (group === "Remove") return "trash";
    if (group === "Update") return "arrow-circle-up";
    return "wrench";
}

/** @param {WhenSpec} when @param {MachineState} state @param {Set<string>} pkgs @param {Set<string>} flatpaks @returns {boolean} */
export function matchesWhen(when, state, pkgs, flatpaks) {
    const w = when || {};
    if (w.pacman && !state.pacman) return false;
    if (w.flatpak && !state.flatpak) return false;
    if (w.aur && !state.aur) return false;
    if (w.multilib && !state.multilib) return false;
    if (w.release && !state.release) return false;
    if (w.notPlatform && state.platform === w.notPlatform) return false;
    if (w.platform && state.platform !== w.platform) return false;
    if (w.pkg && !pkgs.has(w.pkg)) return false;
    if (w.bin) {
        const list = Array.isArray(w.bin) ? w.bin : [w.bin];
        const bins = state.bins || {};
        if (!list.every(b => !!bins[b])) return false;
    }
    return true;
}

/** @param {DoneSpec} done @param {MachineState} state @param {Set<string>} pkgs @param {Set<string>} flatpaks @returns {boolean} */
export function isDone(done, state, pkgs, flatpaks) {
    const d = done || {};
    if (d.pkg) return pkgs.has(d.pkg);
    if (d.flatpak) return flatpaks.has(d.flatpak);
    if (d.bin) return !!(state.bins && state.bins[d.bin]);
    if (d.flag) return !!(state.flags && state.flags[d.flag]);
    return false;
}

/** @param {CatalogItem} item @param {boolean} checked @returns {CatalogRow} */
function toRow(item, checked) {
    const sub = checked
        ? (item.group === "Install" ? "Installed" : "Done") + (item.sub ? " · " + item.sub : "")
        : item.sub;
    const destructive = item.action.type === "pkg-remove" || item.action.type === "flatpak-remove";
    return {
        kind: "catalog",
        id: item.id,
        group: item.group,
        name: item.name,
        sub,
        also: item.also,
        mark: item.icon,
        checked,
        destructive,
        action: item.action,
        user: item.user,
        title: item.title || item.name
    };
}

/**
 * Merge shipped and user catalogs, hide rows that cannot work on this machine,
 * mark already-done rows as checked, pair removable installed apps with Remove rows,
 * and filter by query.
 * @param {CatalogItem[]} shipped
 * @param {CatalogItem[]} user
 * @param {MachineState} state
 * @param {string} [query]
 * @returns {Record<CatalogGroup, CatalogRow[]>}
 */
export function buildCatalogSections(shipped, user, state, query = "") {
    const s = state || {};
    const pkgs = new Set(Array.isArray(s.pkgs) ? s.pkgs : []);
    const flatpaks = new Set(Array.isArray(s.flatpaks) ? s.flatpaks : []);
    const merged = [...(shipped || [])];
    const ids = new Set(merged.map(i => i.id));
    for (const item of user || []) {
        if (!ids.has(item.id)) {
            merged.push(item);
            ids.add(item.id);
        }
    }

    /** @type {CatalogRow[]} */
    const rows = [];
    for (const item of merged) {
        if (!matchesWhen(item.when, s, pkgs, flatpaks)) continue;
        const checked = isDone(item.done, s, pkgs, flatpaks);
        rows.push(toRow(item, checked));
        if (item.removable && item.group === "Install" && checked && item.action.type === "pkg-add" && item.action.pkg) {
            const remId = "remove-" + item.action.pkg;
            if (!ids.has(remId)) {
                ids.add(remId);
                rows.push({
                    kind: "catalog",
                    id: remId,
                    group: "Remove",
                    name: "Remove " + (item.title || item.action.pkg),
                    sub: "Uninstall " + item.action.pkg + " · your own files stay",
                    also: "uninstall delete " + item.also,
                    mark: "trash",
                    checked: false,
                    destructive: true,
                    action: { type: "pkg-remove", pkg: item.action.pkg },
                    user: false,
                    title: item.title || item.action.pkg
                });
            }
        }
    }

    const words = String(query || "").trim().toLowerCase().split(/\s+/).filter(Boolean);
    const filtered = words.length
        ? rows.filter(r => {
            const hay = [r.group, r.name, r.sub, r.also, r.title].join(" ").toLowerCase();
            return words.every(w => hay.includes(w));
        })
        : rows;

    /** @type {Record<CatalogGroup, CatalogRow[]>} */
    const sections = { Install: [], Remove: [], "Set up": [], Update: [] };
    for (const row of filtered) sections[row.group].push(row);
    return sections;
}

/** @param {CatalogRow | null | undefined} row @returns {string} */
export function catalogVerb(row) {
    if (!row) return "";
    if (row.checked) return row.group === "Install" ? "Installed" : "Done";
    if (row.destructive) return "Remove";
    if (row.action.type === "aur-add") return "Review";
    if (row.group === "Install") return "Install";
    if (row.group === "Set up") return "Set up";
    if (row.group === "Update") return "Update";
    return "Run";
}
