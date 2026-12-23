// @ts-check

/** @typedef {{ address: string, cls: string, name: string }} Win */

export const GRACE_MS = 5000;
export const GIVE_UP_MS = 600000;

/** @type {Record<string, string>} */
const ANYWAY = { logout: "Log Out Anyway", reboot: "Restart Anyway", poweroff: "Shut Down Anyway" };

/** @param {string} kind */
export function ends(kind) { return typeof ANYWAY[kind] === "string"; }

/** @param {Win[]} windows @returns {Win[]} */
export function open(windows) {
    return windows.filter(w => w.address && !/^(kuwai-|hyprland-|xdg-desktop-portal|xwaylandvideobridge)/i.test(w.cls));
}

/** @param {Win[]} windows @returns {string[]} */
export function names(windows) {
    return [...new Set(windows.map(w => w.name || w.cls || "An app"))];
}

/**
 * @param {string} kind
 * @param {Win[]} windows
 * @param {() => void} anyway
 * @param {() => void} cancel
 */
export function card(kind, windows, anyway, cancel) {
    const who = names(windows);
    const one = who.length === 1;
    const counted = who.length > 2 || !one && who.join(" and ").length > 24;
    return {
        key: "leaving",
        kind: "update",
        id: "leaving",
        ok: false,
        named: true,
        sticky: true,
        first: true,
        critical: true,
        icon: "power",
        title: counted ? who.length + " apps are still open" : who.join(" and ") + (one ? " is" : " are") + " still open",
        sub: counted ? who.join(", ") : (one ? "It" : "They") + " may be asking you to save",
        act: { secondary: [ANYWAY[kind] || "", anyway], primary: ["Cancel", cancel] }
    };
}
