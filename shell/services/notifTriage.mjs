// @ts-check
import * as Web from "./notifWeb.mjs";
import { namePattern } from "../config/agentRegistry.mjs";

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

const AGENT_NAMES = namePattern();
const AGENT_APPS = new RegExp("^(?:" + AGENT_NAMES + ")$", "i");
const TERMINAL_ENTRIES = /^(?:kitty|ghostty|com\.mitchellh\.ghostty|alacritty|foot|wezterm|org\.wezfurlong\.wezterm)$/;
const AGENT_TITLE = new RegExp("^(?:agent turn complete|approval requested|question requested|plan mode prompt|(?:" + AGENT_NAMES + ")\\b)", "i");
const AGENT_DONE_TITLE = /^(?:agent turn complete|task completed|turn complete|finished)\b/i;
const SYSTEM_SENDER = /^(?:system|kuwai|power|battery|upower)$/i;
export const ECHO_MS = 45000;

/** @param {TriageNotif} n @returns {boolean} */
export function fromKitty(n) {
    const entry = String(n.desktopEntry || "").toLowerCase().replace(/\.desktop$/, "");
    return entry === "kitty" || text(n.app || n.appName).toLowerCase() === "kitty";
}

/** @param {TriageNotif} n @returns {boolean} */
export function fromTerminal(n) {
    const entry = String(n.desktopEntry || "").toLowerCase().replace(/\.desktop$/, "");
    const app = text(n.app || n.appName).toLowerCase();
    return TERMINAL_ENTRIES.test(entry) || TERMINAL_ENTRIES.test(app);
}

/** @param {TriageNotif} n @returns {"" | "needs" | "done"} */
export function agentEcho(n) {
    if (!fromTerminal(n) || kittyCommandDone(n)) return "";
    const title = text(n.summary || n.title);
    const body = text(n.body);
    if (!AGENT_TITLE.test(title)) return "";
    if (AGENT_DONE_TITLE.test(title) || AGENT_DONE_TITLE.test(body)) return "done";
    return "needs";
}

/** @param {string} echo @param {number} now @param {number} muxAt @returns {"drop" | "hold"} */
export function echoVerdict(echo, now, muxAt) {
    return echo === "done" || now - muxAt <= ECHO_MS ? "drop" : "hold";
}

/**
 * @template {{ echo?: string, time: number, discard?: boolean }} T
 * @param {T[] | null | undefined} items @param {number} now @returns {T[]}
 */
export function heldEchoes(items, now) {
    return (items || []).filter(i => !!i.echo && !i.discard && now - i.time <= ECHO_MS);
}

/**
 * @typedef {{
 *   app?: string, title?: string, status?: string, statusTone?: string, severity?: string,
 *   urgency?: number, category?: string, replyable?: boolean, island?: boolean, quiet?: boolean,
 *   jump?: string, agentState?: string, agentTool?: boolean, echo?: string, body?: string
 * }} RouteItem
 * @typedef {{
 *   bar?: string, fullscreen?: boolean, fullscreenMode?: string, muted?: boolean,
 *   centerOpen?: boolean, covered?: boolean, agentsOpen?: boolean
 * }} RouteCtx
 * @typedef {"echo" | "auth" | "agent-needs" | "agent-limit" | "agent-error" | "agent-done" | "assistant"
 *   | "critical" | "call" | "quiet" | "low" | "system" | "warning" | "message" | "news"} RouteKind
 * @typedef {"notch" | "side" | "centre" | "none"} Place
 */

/** @type {Record<RouteKind, Place>} */
export const PLACE = {
    echo: "centre",
    auth: "notch",
    "agent-needs": "notch",
    "agent-limit": "notch",
    "agent-error": "notch",
    "agent-done": "none",
    assistant: "notch",
    critical: "notch",
    call: "notch",
    system: "notch",
    warning: "side",
    message: "side",
    news: "side",
    low: "centre",
    quiet: "centre"
};

/** @param {RouteItem} i @returns {boolean} */
export function isAgent(i) {
    return !!i.jump || i.app === "T3 Code" || (i.app === "Assistant" && /^Done: /.test(i.title || "")) || AGENT_APPS.test(text(i.app));
}

/** @param {RouteItem} i @returns {RouteKind} */
function agentKind(i) {
    if (i.app === "Assistant") return "assistant";
    if (i.jump) {
        if (i.agentTool) return "auth";
        const said = text(i.status) + " " + text(i.title);
        const st = i.agentState || (/needs you|asks|permission/i.test(said) ? "waiting" : /limit/i.test(said) ? "limited" : /error|fail/i.test(said) ? "error" : "done");
        return st === "waiting" ? "agent-needs" : st === "limited" ? "agent-limit" : st === "error" ? "agent-error" : "agent-done";
    }
    if (i.statusTone === "critical") return "agent-error";
    if (/limit/i.test(i.status || "")) return "agent-limit";
    if (i.statusTone === "caution") return "agent-needs";
    if (i.app !== "T3 Code") {
        const said = text(i.status) + " " + text(i.title) + " " + text(i.body);
        if (/limit/i.test(said)) return "agent-limit";
        if (/error|fail/i.test(said)) return "agent-error";
        if (/needs|asks|permission|approv|waiting|question|input|prompt/i.test(said)) return "agent-needs";
    }
    return "agent-done";
}

/** @param {RouteItem} i @returns {RouteKind} */
export function kindOf(i) {
    if (i.echo) return "echo";
    if (isAgent(i)) return agentKind(i);
    if (/^call(?:\.incoming)?$/i.test(i.category || "")) return "call";
    if (Number(i.urgency) === 2 || i.severity === "critical") return "critical";
    if (authAsk(i)) return "auth";
    if (i.quiet) return "quiet";
    if (i.severity === "low" || Number(i.urgency) === 0) return "low";
    if (i.island || (i.severity === "warning" && SYSTEM_SENDER.test(text(i.app)))) return "system";
    if (i.severity === "warning") return "warning";
    if (i.replyable || /^im(?:\.|$)/i.test(i.category || "")) return "message";
    return Web.priority(i);
}

/** @param {RouteItem} i @returns {boolean} */
export function waitsForYou(i) {
    const kind = kindOf(i);
    return kind === "auth" || kind === "agent-needs" || kind === "critical";
}

/** @param {RouteItem} i @param {{ away?: boolean, calm?: boolean, place?: string }} ctx @returns {boolean} */
export function tellsAnyway(i, ctx) {
    return !ctx.away && !ctx.calm && ctx.place === "notch" && !isAgent(i);
}

/** @param {RouteItem} i @returns {boolean} */
export function offersNow(i) { return waitsForYou(i) || kindOf(i) === "call"; }

/** @param {RouteItem} i @returns {0 | 1 | 2 | 3} */
export function rankOf(i) {
    const kind = kindOf(i);
    if (kind === "critical") return 0;
    if (kind === "call" || kind === "auth" || kind === "system" || kind === "warning") return 1;
    return kind === "message" ? 2 : 3;
}

/** @param {RouteItem} i @param {RouteCtx | null | undefined} [ctx] @returns {Place} */
export function placeFor(i, ctx) {
    const c = ctx || {};
    const kind = kindOf(i);
    const place = PLACE[kind];
    if (place === "none" || place === "centre") return place;
    if (isAgent(i)) {
        if (c.agentsOpen) return "centre";
        if (c.bar === "island" && !c.covered) return "notch";
        if (c.centerOpen || c.muted) return "centre";
        if (c.fullscreen) return fullscreenAllows(c.fullscreenMode, rankOf(i), c.muted) ? "side" : "centre";
        return "side";
    }
    if (c.centerOpen) return "centre";
    if (c.muted && kind !== "critical") return "centre";
    if (c.fullscreen) return fullscreenAllows(c.fullscreenMode, rankOf(i), c.muted) ? "notch" : "centre";
    if (place === "notch" && c.covered) return "side";
    return place;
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
