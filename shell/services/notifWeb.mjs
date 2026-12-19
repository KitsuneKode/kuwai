// @ts-check
import { secretForHistory } from "./otp.mjs";

/**
 * @typedef {import("./notifTriage.mjs").RouteItem & {
 *   icon?: string, groupKey?: string, url?: string, full?: string, thread?: string
 * }} Notice
 * @typedef {{ actions?: { identifier: string, text?: string }[], hasInlineReply?: boolean, hints?: { category?: string } }} Handle
 * @typedef {Notice & { time: number, discard?: boolean, fleeting?: boolean, notification?: Handle | null }} Row
 */

const BROWSER = /^(Google Chrome|Chromium|Firefox|Zen Browser|Zen|Ardia|Brave)$/i;
const ORIGIN = /^(?:https:\/\/)?(x\.com|github\.com|mail\.google\.com|web\.whatsapp\.com|(?:www\.)?linkedin\.com)\r?\n\r?\n/i;
/** @type {Record<string,string>} */
const SITES = { "x.com": "X", "github.com": "GitHub", "mail.google.com": "Gmail", "web.whatsapp.com": "WhatsApp", "linkedin.com": "LinkedIn", "www.linkedin.com": "LinkedIn" };
const SEP = " · ";
const WINDOW_MS = 10000;

/** @param {string} [app] */
export function service(app = "") {
    if (typeof app !== "string") return "";
    if (app === "Gmail" || app === "GitHub") return app;
    if (!app.includes(SEP)) return "";
    const parts = app.split(SEP);
    return parts.length === 2 && BROWSER.test(parts[1]) && /^(X|GitHub|Gmail|WhatsApp|LinkedIn)$/.test(parts[0]) ? parts[0] : "";
}

/** @param {string} app */
export function label(app) {
    return service(app) ? app.replace(/ · Google Chrome$/i, " · Chrome").replace(/ · Zen Browser$/i, " · Zen") : app;
}

/** @param {string} app @param {string} dir */
export function icon(app, dir) {
    const name = /^chrome-x\.com__notifications-Profile_\d+$/i.test(app) ? "X" : service(app);
    return name && name !== "WhatsApp" ? dir + name.toLowerCase() + ".svg" : "";
}

/** @param {Notice} item @param {string} dir */
export function brand(item, dir) {
    const app = item.app || "";
    if (BROWSER.test(app)) {
        const body = item.body || "";
        const match = ORIGIN.exec(body);
        if (!match) return;
        item.app = SITES[match[1].toLowerCase()] + SEP + app;
        item.body = body.slice(match[0].length);
        if (service(item.app) === "WhatsApp" && item.title && !item.groupKey)
            item.groupKey = "whatsapp:" + app + ":" + item.title;
    }
    const tile = icon(item.app || "", dir);
    if (tile) item.icon = tile;
}

/** @param {Notice} i */
function protectedNotice(i) {
    return i.severity === "critical" || i.severity === "warning" || Number(i.urgency) === 2
        || /^call(\.|$)/i.test(i.category || "")
        || /\b(security|sign[ -]?in|log[ -]?in|verification|password|passkey|authentication|otp|2fa|access code|yes or a no)\b/i.test([i.status, i.title, i.body].join(" "))
        || secretForHistory(i);
}

/** @param {Notice} i @returns {"message"|"quiet"|"news"} */
export function priority(i) {
    const name = service(i.app);
    if (name === "WhatsApp") return "message";
    if (!name || name === i.app) return "news";
    const title = i.title || "";
    if (/\b(mentioned you|replied to you|sent you a message|new (direct )?message|requested your review|review requested|assigned to you)\b/i.test(title)) return "message";
    const passive = (name === "X" && /\b(liked|reposted) your (post|reply)\b/i.test(title))
        || (name === "LinkedIn" && /^(people you may know|jobs you may be interested in|jobs recommended for you|your weekly digest)\b/i.test(title));
    return passive && !protectedNotice(i) ? "quiet" : "news";
}

/** @param {Handle} n */
function controls(n) {
    return JSON.stringify([!!n.hasInlineReply, (n.actions || []).map(a => [a.identifier, a.identifier === "default" ? "" : a.text])]);
}

/**
 * @template {Row} T
 * @param {T[]} rows @param {Notice} incoming @param {Handle} handle @param {number} now
 * @returns {T | undefined}
 */
export function copyOf(rows, incoming, handle, now) {
    const name = service(incoming.app);
    if (/^call(\.|$)/i.test(handle.hints?.category || "")) return;
    if (!name || !incoming.title || !incoming.body || /(?:…|\.\.\.)\s*$/.test(incoming.body) || protectedNotice(incoming)) return;
    const native = name === incoming.app;
    if (native && (!incoming.groupKey || !incoming.url)) return;
    return rows.find(row => {
        if (row.discard || row.fleeting || !row.notification || now < row.time || now - row.time > WINDOW_MS) return false;
        if (name !== service(row.app) || row.title !== incoming.title || row.body !== incoming.body || protectedNotice(row)) return false;
        if (native !== (row.app === name)) {
            const feed = native ? incoming : row;
            const browser = native ? row.notification : handle;
            return !!feed.groupKey && !!feed.url && !browser.hasInlineReply && !(browser.actions || []).some(a => a.identifier !== "default");
        }
        return (row.groupKey || "") === (incoming.groupKey || "") && (row.url || "") === (incoming.url || "")
            && (row.status || "") === (incoming.status || "") && (row.full || "") === (incoming.full || "")
            && (row.thread || "") === (incoming.thread || "") && controls(row.notification) === controls(handle);
    });
}
