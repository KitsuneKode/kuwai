// @ts-check

/**
 * @typedef {{ identifier?: string, id?: string }} NotifAction
 * @typedef {{
 *   app?: string, appName?: string, summary?: string, title?: string, body?: string,
 *   desktopEntry?: string, urgency?: number, transient?: boolean,
 *   hints?: Record<string, unknown>, actions?: (NotifAction | null | undefined)[]
 * }} TriageNotif
 * @typedef {{ appId?: string, class?: string, title?: string }} FocusedWindow
 * @typedef {{ kind?: string, critical?: boolean }} TriageCard
 */

const IMAGE = /\.(jpe?g|png|webp|gif|bmp|avif|mp4|webm|mkv|mov)$/i;
const LEVEL = /^\s*(?:(?:volume|brightness|mic(?:rophone)?)\s*:?\s*)?(?:\d{1,3}\s*%|muted|unmuted)\s*$|^\s*(?:volume|brightness|muted|unmuted)\s*$/i;
const STATUS_SENDER = /^(?:|notify-send|swww|awww|waypaper|variety|kuwai|(?:\S+\s)?(?:alert|notify)|.*\bwallpapers?\b.*|(?:volume|brightness|sound|audio|osd|mic(?:rophone)?|swayosd|wireplumber|pamixer))$/i;
const FAILURE = /\b(fail(ed|ure)?|error|not (found|installed)|unavailable|couldn'?t|can'?t)\b/i;

/** @param {unknown} v @returns {string} */
function text(v) { return String(v || "").replace(/<[^>]*>/g, "").replace(/\s+/g, " ").trim(); }
/** @param {TriageNotif | null | undefined} n @param {string} k @returns {unknown} */
function hint(n, k) { return n && n.hints ? n.hints[k] : undefined; }
/** @param {TriageNotif | null | undefined} n @returns {boolean} */
function actionless(n) { return !n || !(n.actions || []).some(a => a && (a.identifier || a.id) && (a.identifier || a.id) !== "default"); }

/** @param {TriageNotif} n @returns {boolean} */
export function statusNotice(n) {
    const app = text(n.app || n.appName);
    const title = text(n.summary || n.title);
    if (/live wallpaper/i.test(app)) return true;
    if (actionless(n) && /^wallpaper set for/i.test(title)) return true;
    if (actionless(n) && IMAGE.test(title) && !/\s/.test(title) && STATUS_SENDER.test(app)) return true;
    if (actionless(n) && LEVEL.test(title)) return true;
    if (!STATUS_SENDER.test(app)) return false;
    const sync = String(hint(n, "x-canonical-private-synchronous") || hint(n, "x-dunst-stack-tag") || "");
    if (/^(brightness|volume|audio|sink|mic)$/i.test(sync)) return true;
    return hint(n, "value") !== undefined && actionless(n);
}

/** @param {TriageNotif} i @returns {boolean} */
export function storedStatus(i) {
    const app = text(i.app);
    const title = text(i.summary || i.title);
    if (/live wallpaper/i.test(app) || /^wallpaper set for/i.test(title)) return true;
    return IMAGE.test(title) && !/\s/.test(title) && STATUS_SENDER.test(app);
}

/** @param {string} s @returns {string} */
function escaped(s) { return s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"); }

/** @param {TriageNotif} n @returns {boolean} */
export function kittyCommandDone(n) {
    const app = text(n.app || n.appName).toLowerCase();
    const title = text(n.summary || n.title).toLowerCase();
    return (app === "kitty" || title === "kitty") && /^command\b/i.test(text(n.body));
}

/** @param {TriageNotif} n @param {FocusedWindow | null | undefined} focused @returns {boolean} */
export function fromFocused(n, focused) {
    if (!focused || !actionless(n) || Number(n.urgency) === 2) return false;
    const names = [focused.appId, focused.class].map(s => String(s || "").toLowerCase().replace(/\.desktop$/, "")).filter(s => s);
    const from = [n.desktopEntry, n.app || n.appName].map(s => String(s || "").toLowerCase().replace(/\.desktop$/, "")).filter(s => s);
    if (!from.some(f => names.some(x => x === f || x.endsWith("." + f) || f.endsWith("." + x)))) return false;
    const title = text(n.summary || n.title).toLowerCase();
    const window = String(focused.title || "").toLowerCase();
    if (kittyCommandDone(n)) return true;
    return title.length >= 3 && new RegExp("(^|\\W)" + escaped(title) + "($|\\W)").test(window);
}

/** @param {TriageNotif} i @returns {boolean} */
export function authAsk(i) {
    return i.app === "Sudo" || /is asking (for your password|you to log in)|is waiting for a yes or a no/i.test(text(i.body));
}

/** @param {TriageNotif} n @param {FocusedWindow | null | undefined} [focused] @returns {"keep" | "toast" | "drop"} */
export function triage(n, focused) {
    if (Number(n.urgency) === 2) return "keep";
    if (statusNotice(n)) return FAILURE.test(text(n.summary || n.title) + " " + text(n.body)) ? "toast" : "drop";
    if (fromFocused(n, focused)) return "drop";
    if (n.transient) return "toast";
    return "keep";
}

/** @param {string | null | undefined} mode @param {number} rank @param {boolean} [muted] @returns {boolean} */
export function fullscreenAllows(mode, rank, muted) {
    const m = mode || "important";
    if (m === "off") return false;
    if (rank === 0) return true;
    return m === "important" && rank <= 2 && !muted;
}

/** @param {string | null | undefined} level @returns {0 | 1 | 3} */
export function levelRank(level) {
    return level === "crit" ? 0 : level === "warn" ? 1 : 3;
}

const TOLD_CARDS = ["alarm", "reminder", "timer"];
const ASKING_CARDS = ["meeting", "output"];

/** @param {TriageCard | null | undefined} card @returns {0 | 1 | 2 | 3} */
export function cardRank(card) {
    const kind = card && card.kind || "";
    if (card && card.critical) return 0;
    if (TOLD_CARDS.indexOf(kind) >= 0) return 1;
    if (ASKING_CARDS.indexOf(kind) >= 0) return 2;
    return 3;
}
