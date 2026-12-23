// @ts-check
import { entryKeys, norm } from "./appmatch.mjs";

/** @typedef {{ id?: string, name?: string, startupClass?: string, command?: string[], noDisplay?: boolean }} App */

const LAUNCHERS = ["env", "sh", "bash", "zsh", "python", "python3", "node", "bun", "electron", "java", "flatpak", "snap", "kitty", "xdgopen", "gtklaunch", "sudo", "pkexec"];

/** @param {unknown} path @returns {string} */
function base(path) {
    return String(path || "").split("/").pop() || "";
}

/**
 * @template {App} E
 * @param {unknown} exe a program's path, or an app's own name
 * @param {E[]} apps @returns {E | null}
 */
export function appOf(exe, apps) {
    const path = String(exe || "").replace(/ \(deleted\)$/, "");
    const name = norm(base(path));
    if (name.length < 2 || LAUNCHERS.indexOf(name.replace(/\d+$/, "")) >= 0) return null;
    const shown = (apps || []).filter(a => a && a.id && a.name && !a.noDisplay);
    const parts = path.split("/").filter(p => p && ["opt", "usr", "lib", "bin", "app", "share", "local"].indexOf(p) < 0);
    const folder = norm(parts.filter((p, i) => p !== parts[i - 1]).join(""));
    return shown.find(a => (a.command || [])[0] === path && path !== "")
        || shown.find(a => entryKeys(a).indexOf(name) >= 0)
        || shown.find(a => norm(base((a.command || [])[0])) === name)
        || (path.startsWith("/opt/") && shown.find(a => entryKeys(a).indexOf(folder) >= 0))
        || null;
}

/** @param {unknown} action @param {boolean} reopens @returns {"reopen" | "why" | ""} */
export function meaning(action, reopens) {
    if (action === "reopen" || action === "default" && reopens) return "reopen";
    return action === "why" || action === "default" ? "why" : "";
}
