// @ts-check

export const MAX_W = 320;
export const MAX_H = 180;
export const SETTLE_MS = 1500;
export const GIVE_UP_MS = 4000;

const PRIVATE = /private browsing|incognito|inprivate|\(private\)|private window/i;

/**
 * @typedef {{ identity?: string, dbusName?: string, desktopEntry?: string, trackTitle?: string, trackArtUrl?: string, metadata?: Record<string, unknown> }} FramePlayer
 * @typedef {{ address?: string, title?: string, lastIpcObject?: { class?: string, initialClass?: string, title?: string, pid?: number } }} FrameWindow
 * @typedef {{ locked?: boolean, screensOff?: boolean, saver?: boolean, sharing?: boolean, recording?: boolean }} FrameGate
 */

/** @param {FramePlayer | null | undefined} p @param {boolean} stopped @returns {string} */
export function trackKey(p, stopped) {
    if (!p || stopped) return "";
    const title = String(p.trackTitle || "").trim();
    if (title.length < 3) return "";
    const who = String(p.dbusName || p.desktopEntry || p.identity || "");
    const metadata = p.metadata || {};
    return [who, title, metadata["xesam:url"] || "", metadata["mpris:trackid"] || ""].join("\u001f");
}

/** @param {string} value */
function app(value) {
    const name = value.toLowerCase().replace(/^org\.mpris\.mediaplayer2\./, "");
    if (/(^|[. -])(google-?chrome|google chrome|chrome|chromium)([. -]|$)/.test(name)) return "chromium";
    const match = name.match(/(?:^|[. -])(zen|mpv|firefox|brave|vivaldi|librewolf|floorp|microsoft-edge|opera|vlc|celluloid)(?:[. -]|$)/);
    return match ? match[1] : "";
}

/** @param {FramePlayer} p */
function playerApp(p) {
    return app(p.desktopEntry || "") || app(p.identity || "") || app(p.dbusName || "");
}

/** @param {FramePlayer | null} p @param {boolean} wideArt */
export function videoKind(p, wideArt) {
    if (!p) return "";
    const who = playerApp(p);
    const url = String((p.metadata || {})["xesam:url"] || "");
    const title = String(p.trackTitle || "");
    const audio = /\.(?:mp3|m4a|flac|wav|ogg|opus|aac|wma|aiff|oga|alac)(?:$|[?#])/i;
    if (audio.test(url) || audio.test(title)) return "";
    const film = /\.(?:mkv|mp4|webm|avi|mov|m4v|mpe?g|m3u8|ts)(?:$|[?#])/i;
    if (who === "mpv" || who === "vlc")
        return film.test(url) || film.test(title) || wideArt || !hasArt(p) ? who : "";
    const browser = /^(firefox|zen|librewolf|floorp)$/.test(who) ? "firefox" : who === "chromium" ? "chrome" : "";
    if (!browser) return "";
    const host = (url.match(/^https?:\/\/([^/?#:]+)(?:[/?#:]|$)/i) || [])[1] || "";
    if (/(^|\.)(music\.youtube\.com|spotify\.com|soundcloud\.com|music\.apple\.com|bandcamp\.com)$/i.test(host)
        || /\bYouTube Music\b/i.test(title)) return "";
    const site = /(^|\.)(youtube\.com|youtu\.be|hotstar\.com|netflix\.com|primevideo\.com|disneyplus\.com|vimeo\.com|twitch\.tv|crunchyroll\.com|jiocinema\.com|sonyliv\.com|zee5\.com|hulu\.com|max\.com)$/i;
    const named = /\b(YouTube|(?:Jio)?Hotstar|Netflix|Prime Video|Vimeo|Twitch|Crunchyroll)\b|\bDisney\+/i.test(title);
    return wideArt || film.test(url) || site.test(host) || named ? browser : "";
}

/** @param {FramePlayer} p @param {FrameWindow[]} windows */
export function sourceWindow(p, windows) {
    const title = String(p.trackTitle || "").toLowerCase().trim().replace(/^watch /, "");
    const who = playerApp(p);
    if (!who || title.length < 3) return null;
    const matches = windows.filter(w => {
        const ipc = w.lastIpcObject || {};
        if ((app(ipc.class || "") || app(ipc.initialClass || "")) !== who) return false;
        const name = String(w.title || "").toLowerCase().trim().replace(/^watch /, "");
        return name === title || (name.startsWith(title) && /^\s+[-|:\u2013\u2014]/.test(name.slice(title.length)));
    });
    return matches.length === 1 && !privateWindow(matches[0]) ? matches[0] : null;
}

/** @param {FrameWindow | null | undefined} w @returns {string} */
export function windowAddress(w) {
    const a = w ? String(w.address || "").replace(/^0x/i, "") : "";
    return /^[0-9a-fA-F]+$/.test(a) ? a.toLowerCase() : "";
}

/** @param {FrameWindow | null | undefined} w @returns {boolean} */
export function privateWindow(w) {
    if (!w) return false;
    const o = w.lastIpcObject || {};
    return [w.title, o.title, o.class, o.initialClass].some(s => PRIVATE.test(String(s || "")));
}

/** @param {FrameGate} g @returns {boolean} */
export function allowed(g) {
    return !g.locked && !g.screensOff && !g.saver && !g.sharing && !g.recording;
}

/** @param {FramePlayer | null | undefined} p @returns {boolean} */
export function hasArt(p) {
    return !!(p && String(p.trackArtUrl || ""));
}

/**
 * @param {{ key: string, settled: boolean, gate: FrameGate, player: FramePlayer | null | undefined, window: FrameWindow | null | undefined, stillKey: string, failedKey: string }} s
 * @returns {boolean}
 */
export function wantsCapture(s) {
    if (!s.key || !s.settled || !allowed(s.gate) || hasArt(s.player)) return false;
    if (s.stillKey === s.key || s.failedKey === s.key) return false;
    return !!windowAddress(s.window) && !privateWindow(s.window);
}

/**
 * @param {{ key: string, address: string }} taken
 * @param {{ key: string, address: string }} now
 * @returns {boolean}
 */
export function stillFits(taken, now) {
    return !!taken.key && taken.key === now.key && !!taken.address && taken.address === now.address;
}

/** @param {number} w @param {number} h @returns {{ width: number, height: number }} */
export function stillSize(w, h) {
    if (!(w > 0) || !(h > 0)) return { width: MAX_W, height: MAX_H };
    const k = Math.min(1, MAX_W / w, MAX_H / h);
    return { width: Math.max(1, Math.round(w * k)), height: Math.max(1, Math.round(h * k)) };
}

/** @param {FrameWindow | null | undefined} w @returns {string[]} */
export function captionArgs(w) {
    const pid = Number(w && w.lastIpcObject && w.lastIpcObject.pid);
    const title = String(w && w.title || "").trim();
    return Number.isInteger(pid) && pid > 1 && title && !privateWindow(w) ? [String(pid), title] : [];
}

/** @param {number} code @param {string} said @param {string} identity @returns {string} */
export function captionWords(code, said, identity) {
    if (code === 0) return said === "on" ? "Subtitles on" : said === "off" ? "Subtitles off" : "Pressed the page’s subtitles button";
    const name = /zen/i.test(identity) ? "Zen" : /chrom/i.test(identity) ? "Chrome" : /firefox/i.test(identity) ? "Firefox" : "The browser";
    if (code === 3) return name + " hides its page buttons. Use CC there.";
    if (code === 4) return "This page has no subtitles button";
    if (code === 5) return "This site has a subtitles menu. Choose there.";
    if (code === 6) return "More than one film fits. Use CC on the page.";
    return "Couldn’t reach the page. Use CC there.";
}
