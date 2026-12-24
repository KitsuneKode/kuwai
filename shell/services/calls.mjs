// @ts-check

/**
 * @typedef {{ app?: string, desktopEntry?: string, title?: string, body?: string, category?: string }} CallNotif
 * @typedef {{ name: string, how: "voice" | "video" | "huddle" | "", via: string, named: "title" | "body" }} Call
 * @typedef {{ id: string, text: string }} Action
 */

export const CALL_MS = 120000;

const APPS = /\b(signal|telegram|discord|vesktop|webcord|legcord|slack|whatsapp|zapzap|whatsie|teams|kde ?connect|gsconnect|element|messenger|skype|zoom)\b|kdeconnect/i;
const PHONE = /\b(kde ?connect|gsconnect)\b|kdeconnect/i;
const KIND = "(?:(voice|audio|video|phone|huddle)(?: and video)? )?";
const END = "[\\s.…!]*$";
const RING = new RegExp("^(?:you have an? )?incoming (?:group )?" + KIND + "call" + END, "i");
const FROM = new RegExp("^incoming (?:group )?" + KIND + "call from (.{1,120}?)" + END, "i");
const CALLING = new RegExp("^(.{1,120}?) is calling you(?:,? and .*|, .*)?" + END, "i");
const BARE = new RegExp("^is calling you" + END, "i");
const HUDDLE = new RegExp("^(.{1,120}?) (?:is inviting|has invited|invited) you to (?:a|their) huddle(?: in .*)?" + END, "i");
const ELSEWHERE = [
    [/^eingehender (video|sprach)?anruf[\s.…]*$/i, "video"],
    [/^appel (vidéo |vocal |audio )?entrant[\s.…]*$/i, "vidéo "],
    [/^(video)?llamada (?:de voz )?entrante[\s.…]*$/i, "video"],
    [/^chamada de (voz|vídeo) recebida[\s.…]*$/i, "vídeo"],
    [/^(video)?chiamata in arrivo[\s.…]*$/i, "video"],
    [/^inkomende (video-?|spraak)?oproep[\s.…]*$/i, "video-"],
];

/** @param {unknown} v */
function plain(v) { return String(v || "").replace(/<[^>]*>/g, "").replace(/\s+/g, " ").trim(); }

/** @param {string | undefined} word @returns {Call["how"]} */
function howOf(word) {
    const w = String(word || "").toLowerCase();
    return w === "video" ? "video" : w === "huddle" ? "huddle" : w ? "voice" : "";
}

/** @param {string} line @returns {{ name: string, how: Call["how"] } | null} */
function said(line) {
    /** @type {RegExpMatchArray | null} */
    let m = line.match(FROM);
    if (m) return { name: m[2], how: howOf(m[1]) };
    m = line.match(RING);
    if (m) return { name: "", how: howOf(m[1]) };
    if (BARE.test(line)) return { name: "", how: "" };
    m = line.match(CALLING);
    if (m) return { name: m[1], how: "" };
    m = line.match(HUDDLE);
    if (m) return { name: m[1], how: "huddle" };
    for (const [rule, video] of ELSEWHERE) {
        m = line.match(/** @type {RegExp} */ (rule));
        if (m) return { name: "", how: String(m[1] || "").toLowerCase() === video ? "video" : m[1] ? "voice" : "" };
    }
    return null;
}

/** @param {CallNotif | null | undefined} n @returns {Call | null} */
export function ringing(n) {
    if (!n) return null;
    const category = String(n.category || "").toLowerCase();
    if (/^call\.(ended|unanswered)$/.test(category)) return null;
    const app = plain(n.app), title = plain(n.title), body = plain(n.body);
    const known = APPS.test(app) || APPS.test(String(n.desktopEntry || ""));
    const marked = category === "call" || category === "call.incoming";
    if (!known && !marked) return null;
    const phone = PHONE.test(app) || PHONE.test(String(n.desktopEntry || ""));
    const inBody = said(body), inTitle = inBody ? null : said(title);
    if (!inBody && !inTitle && !marked) return null;
    /** @type {Call} */
    const call = { name: "", how: (inBody || inTitle || { how: "" }).how, via: app, named: "title" };
    if (inBody && inBody.name) { call.name = inBody.name; call.named = "body"; if (phone && title) call.via = title; }
    else if (inTitle) { call.name = inTitle.name || body; call.named = inTitle.name ? "title" : "body"; }
    else call.name = title;
    if (!call.name || call.name.toLowerCase() === app.toLowerCase()) call.name = "";
    if (phone && !call.how) call.how = "voice";
    return call;
}

/** @param {Call} call @param {boolean} hidden */
export function callerName(call, hidden) {
    return hidden && call.named === "body" ? "Incoming call" : call.name || "Incoming call";
}

/** @param {Call} call */
export function callLine(call) {
    const what = call.how === "video" ? "Video call" : call.how === "huddle" ? "Huddle" : call.how === "voice" ? "Voice call" : "Call";
    return call.via ? what + " · " + call.via : what;
}

const ANSWER = /^(?:answer|accept|join|pick up|annehmen|antworten|accepter|répondre|contestar|aceptar|atender|aceitar|rispondi|accetta|opnemen)\b/i;
const DECLINE = /^(?:decline|reject|hang ?up|deny|ablehnen|refuser|rechazar|recusar|rifiuta|weigeren)\b/i;

/** @param {ReadonlyArray<Action> | null | undefined} actions @returns {{ answer: Action | null, decline: Action | null, more: Action[] }} */
export function offers(actions) {
    const list = (actions || []).filter(a => a && a.id && a.id !== "default" && a.id !== "inline-reply");
    /** @param {RegExp} rule */
    const one = rule => list.find(a => rule.test(plain(a.text)) || rule.test(a.id)) || null;
    const answer = one(ANSWER), decline = one(DECLINE);
    return { answer, decline, more: list.filter(a => a !== answer && a !== decline).slice(0, 2) };
}

/** @param {number} at @param {number} now */
export function ringLeft(at, now) { return Math.max(5000, Math.min(CALL_MS, CALL_MS - (now - at))); }
