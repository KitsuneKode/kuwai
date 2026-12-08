// @ts-check

export const MAX_LINES = 2000;
export const MAX_TEXT = 400;
export const MAX_BODY = 200000;

/**
 * @typedef {{ t: number, text: string }} Line
 * @typedef {{ status: "synced" | "plain" | "instrumental" | "none" | "error", lines: Line[], synced: boolean, source: string }} Lyrics
 * @typedef {{ title: string, artist: string, album: string, length: number }} Track
 */

const STAMP = /\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]/g;
const LEAD = /^(?:\s*\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\])+/;
const OFFSET = /^\s*\[offset:\s*([+-]?\d+)\s*\]\s*$/i;
const TAG = /^\s*\[[a-z#]+:[^\]]*\]\s*$/i;

/** @param {string} mm @param {string} ss @param {string | undefined} frac @returns {number} */
export function seconds(mm, ss, frac) {
    const m = Number(mm), s = Number(ss);
    if (!isFinite(m) || !isFinite(s) || s >= 60) return -1;
    const f = frac ? Number(frac) / Math.pow(10, frac.length) : 0;
    return m * 60 + s + f;
}

/** @param {unknown} v @returns {string} */
function clean(v) {
    if (typeof v !== "string") return "";
    const t = v.replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/g, "").trim();
    return t.length > MAX_TEXT ? t.slice(0, MAX_TEXT) : t;
}

/** @param {unknown} text @returns {Line[]} */
export function parseLrc(text) {
    if (typeof text !== "string" || !text) return [];
    const body = text.length > MAX_BODY ? text.slice(0, MAX_BODY) : text;
    let offset = 0;
    /** @type {Line[]} */
    const out = [];
    for (const raw of body.split(/\r?\n/)) {
        const off = OFFSET.exec(raw);
        if (off) { offset = Number(off[1]) / 1000; continue; }
        const lead = LEAD.exec(raw);
        if (!lead) continue;
        const words = clean(raw.slice(lead[0].length));
        const stamp = new RegExp(STAMP.source, "g");
        for (let m = stamp.exec(lead[0]); m; m = stamp.exec(lead[0])) {
            const t = seconds(m[1], m[2], m[3]);
            if (t >= 0) out.push({ t, text: words });
        }
        if (out.length >= MAX_LINES) break;
    }
    for (const l of out) l.t = Math.max(0, l.t - offset);
    out.sort((a, b) => a.t - b.t);
    return out.slice(0, MAX_LINES);
}

/** @param {unknown} text @returns {Line[]} */
export function parsePlain(text) {
    if (typeof text !== "string" || !text) return [];
    const body = text.length > MAX_BODY ? text.slice(0, MAX_BODY) : text;
    return body.split(/\r?\n/).filter(l => !TAG.test(l)).map(l => ({ t: -1, text: clean(l) })).slice(0, MAX_LINES);
}

/** @param {Line[]} lines @param {number} at @returns {number} */
export function activeIndex(lines, at) {
    const n = (lines || []).length;
    if (!n || !(at >= 0) || lines[0].t < 0 || at < lines[0].t) return -1;
    let lo = 0, hi = n - 1;
    while (lo < hi) {
        const mid = (lo + hi + 1) >> 1;
        if (lines[mid].t <= at) lo = mid; else hi = mid - 1;
    }
    return lo;
}

/** @param {unknown} v @returns {Lyrics} */
export function fromHelper(v) {
    /** @type {Lyrics} */
    const none = { status: "none", lines: [], synced: false, source: "" };
    if (!v || typeof v !== "object") return { status: "error", lines: [], synced: false, source: "" };
    const d = /** @type {Record<string, unknown>} */ (v);
    const source = typeof d.source === "string" ? d.source.slice(0, 40) : "";
    if (d.status === "error") return { status: "error", lines: [], synced: false, source };
    if (d.instrumental === true) return { status: "instrumental", lines: [], synced: false, source };
    const synced = parseLrc(d.synced);
    if (synced.some(l => l.text !== "")) return { status: "synced", lines: synced, synced: true, source };
    const plain = parsePlain(d.plain);
    if (plain.some(l => l.text !== "")) return { status: "plain", lines: plain, synced: false, source };
    return Object.assign(none, { source });
}

/** @param {string} line @returns {Lyrics} */
export function parseHelperLine(line) {
    if (typeof line !== "string" || !line.trim() || line.length > MAX_BODY * 3) return fromHelper(null);
    try { return fromHelper(JSON.parse(line)); } catch (e) { return fromHelper(null); }
}

/** @param {Track} track @returns {string[]} */
export function helperArgs(track) {
    const title = clean(track && track.title);
    const artist = clean(track && track.artist);
    if (!title || !artist) return [];
    const out = ["--title", title, "--artist", artist];
    const album = clean(track.album);
    if (album) out.push("--album", album);
    const len = Math.round(Number(track.length) || 0);
    if (len > 0 && len < 86400) out.push("--duration", String(len));
    return out;
}

/** @param {Track} track @returns {string} */
export function trackKey(track) {
    return helperArgs(track).join("\u0001");
}

/** @param {Line} line @param {boolean} canSeek @param {number} length @returns {number} */
export function seekFraction(line, canSeek, length) {
    if (!canSeek || !line || !(line.t >= 0) || !(length > 0)) return -1;
    return Math.max(0, Math.min(1, line.t / length));
}
