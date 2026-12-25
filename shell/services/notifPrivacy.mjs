// @ts-check
import * as Triage from "./notifTriage.mjs";

/**
 * @typedef {{ app?: string, title?: string, body?: string, severity?: string, jump?: string, desktopEntry?: string }} PrivacyItem
 * @typedef {{ sharing?: boolean, privateSenders?: string, place?: string, mode?: string, sealed?: boolean }} PrivacyCtx
 * @typedef {{ title?: string, private?: boolean }} PrivacyEvent
 */

export const chatApps = /\b(zapzap|whatsapp|telegram|signal|discord|slack|element|messenger|beeper)\b/i;
export const mailApps = /\b(gmail|mail|thunderbird|betterbird|evolution|geary|kmail|mailspring|outlook|proton ?mail|tutanota|fastmail)\b/i;
export const textApps = /\b(sms|messages|kde ?connect|kdeconnect)\b/i;
export const webApps = /\b(firefox|librewolf|floorp|zen|ardia|chrom(e|ium)|brave|vivaldi|opera|microsoft edge|epiphany|gnome web|falkon|qutebrowser)\b/i;
export const LOCK_GLANCE = 96;
export const LOCK_READ = 600;

/** @param {PrivacyItem} item @returns {boolean} */
export function personal(item) {
    const app = String(item.app || "");
    return chatApps.test(app) || mailApps.test(app) || textApps.test(app);
}

export const sensitiveText = /\b(password|passcode|passphrase|cvv|upi pin|atm pin|pin is|card (number|ending)|account (number|no))\b/i;

/** @param {PrivacyItem} item @returns {boolean} */
export function unvouched(item) {
    const app = String(item.app || "").trim();
    return app === "" || app.toLowerCase() === "notification" || webApps.test(app);
}

/**
 * An agent's or a terminal's notice: its text is a command, a file or a reply.
 * @param {PrivacyItem} item @returns {boolean}
 */
export function fromAgent(item) {
    return Triage.isAgent(item) || Triage.fromTerminal(item) || Triage.kittyCommandDone(item);
}

/** @param {unknown} text @param {number} [max] @returns {string} */
export function glance(text, max) {
    const cap = max || LOCK_GLANCE;
    const line = String(text || "").replace(/\s+/g, " ").trim();
    return line.length > cap ? line.slice(0, cap - 1).trim() + "…" : line;
}

/** @param {unknown} text @returns {string} */
export function reading(text) {
    const lines = String(text || "").split(/\r?\n/).map(l => l.replace(/\s+/g, " ").trim()).filter(l => l !== "").join("\n");
    return lines.length > LOCK_READ ? lines.slice(0, LOCK_READ - 1).trim() + "…" : lines;
}

/** @param {unknown} list @returns {string[]} */
export function senders(list) {
    return String(list || "").split(",").map(s => s.trim().toLowerCase()).filter(s => s.length > 0);
}

/** @param {PrivacyItem} item @param {unknown} list @returns {boolean} */
export function fromPrivateSender(item, list) {
    const who = (String(item.title || "") + " " + String(item.app || "")).toLowerCase();
    return senders(list).some(s => who.includes(s));
}

/** @param {PrivacyItem | null | undefined} item @param {PrivacyCtx} ctx @returns {boolean} */
export function hidden(item, ctx) {
    if (!item) return false;
    if (ctx.sharing || ctx.sealed) return true;
    const urgent = item.severity === "critical" || item.severity === "warning";
    if (fromPrivateSender(item, ctx.privateSenders)) return true;
    if (sensitiveText.test(String(item.title || "") + " " + String(item.body || ""))) return true;
    const mine = personal(item);
    if (ctx.place === "lock") return (mine || unvouched(item) || fromAgent(item)) && ctx.mode !== "never";
    if (urgent) return false;
    return mine && ctx.mode === "always";
}

/** @param {PrivacyEvent | null | undefined} event @param {PrivacyCtx} ctx @returns {string} */
export function eventTitle(event, ctx) {
    if (!event || ctx.sharing || ctx.sealed || event.private) return "";
    const title = String(event.title || "").replace(/\s+/g, " ").trim();
    if (!title || title === "(No title)" || sensitiveText.test(title)) return "";
    if (fromPrivateSender({ title: title }, ctx.privateSenders)) return "";
    if (ctx.place === "desktop") return ctx.mode === "always" ? "" : title;
    return ctx.mode === "never" ? title : "";
}

/** @param {unknown} list @param {unknown} name @returns {string} */
export function toggleSender(list, name) {
    const n = String(name || "").trim();
    if (!n) return String(list || "");
    const have = senders(list);
    const parts = String(list || "").split(",").map(s => s.trim()).filter(s => s);
    return have.includes(n.toLowerCase()) ? parts.filter(s => s.toLowerCase() !== n.toLowerCase()).join(", ") : parts.concat([n]).join(", ");
}
