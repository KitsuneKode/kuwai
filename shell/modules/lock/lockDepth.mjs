// @ts-check

/**
 * @typedef {{ x: number, y: number, z: number, w: number }} Crop
 * @typedef {{ width: number, height: number }} Size
 * @typedef {{ y: number, hidden: number, deep: boolean }} Place
 */

export const DIGIT_MOST = 0.45;
export const TOTAL_MOST = 0.3;
export const TOTAL_LEAST = 0.07;
const LIKED = 0.13;
const STEP = 0.01;

/** @param {unknown} cover @returns {cover is string[]} */
export function readable(cover) {
    return Array.isArray(cover) && cover.length > 0 && cover.every(r => typeof r === "string" && r.length === cover[0].length && /^[0-9]+$/.test(r));
}

/** @param {string[]} cover @param {Crop} crop @param {number} x0 @param {number} y0 @param {number} x1 @param {number} y1 @returns {number} */
export function covered(cover, crop, x0, y0, x1, y1) {
    const rows = cover.length, cols = cover[0].length, n = 8;
    let sum = 0;
    for (let j = 0; j < n; j++) {
        for (let i = 0; i < n; i++) {
            const u = crop.x + (x0 + (x1 - x0) * (i + 0.5) / n) * crop.z, v = crop.y + (y0 + (y1 - y0) * (j + 0.5) / n) * crop.w;
            sum += Number(cover[Math.max(0, Math.min(rows - 1, Math.floor(v * rows)))][Math.max(0, Math.min(cols - 1, Math.floor(u * cols)))]) / 9;
        }
    }
    return sum / (n * n);
}

/**
 * Where the clock stands so something is in front of it and every digit still reads.
 * @param {unknown} cover @param {Crop} crop @param {Size} clock share of the screen @param {number} from @param {number} to
 * @returns {Place}
 */
export function place(cover, crop, clock, from, to) {
    const rest = { y: from, hidden: 0, deep: false };
    if (!readable(cover) || !(clock.width > 0) || !(clock.height > 0)) return rest;
    const left = (1 - clock.width) / 2, digit = clock.width / 4;
    /** @type {Place | null} */
    let best = null;
    let bestScore = Infinity;
    for (let y = from; y <= to + 1e-9; y += STEP) {
        const parts = [0, 1, 2, 3].map(i => covered(cover, crop, left + i * digit, y, left + (i + 1) * digit, y + clock.height));
        const hidden = (parts[0] + parts[1] + parts[2] + parts[3]) / 4;
        if (hidden < TOTAL_LEAST || hidden > TOTAL_MOST || Math.max(...parts) > DIGIT_MOST) continue;
        const score = Math.abs(hidden - LIKED) + (y - from) * 0.05;
        if (score < bestScore) { bestScore = score; best = { y: Math.round(y * 1000) / 1000, hidden: hidden, deep: true }; }
    }
    return best || rest;
}

/**
 * As large as the picture allows: the asked size first, then smaller, then in front of everything at the asked size.
 * @param {unknown} cover @param {Crop} crop @param {Size} clock @param {number} from @param {number} to
 * @returns {Place & { scale: number }}
 */
export function fit(cover, crop, clock, from, to) {
    for (const scale of [1, 0.85, 0.72]) {
        const got = place(cover, crop, { width: clock.width * scale, height: clock.height * scale }, from, to);
        if (got.deep) return Object.assign(got, { scale: scale });
    }
    return { y: from, hidden: 0, deep: false, scale: 1 };
}

/** @param {unknown} text @returns {{ ok: boolean, mask: string, cover: string[], why: string }} */
export function parse(text) {
    const none = { ok: false, mask: "", cover: [], why: "unreadable" };
    try {
        const d = JSON.parse(String(text || ""));
        if (d && d.ok === true && typeof d.mask === "string" && d.mask.startsWith("/") && readable(d.cover)) return { ok: true, mask: d.mask, cover: d.cover, why: "" };
        return Object.assign(none, { why: d && typeof d.why === "string" ? d.why : "unreadable" });
    } catch (e) { return none; }
}

/** @param {string} why @returns {string} */
export function reason(why) {
    if (why === "tools") return "Not available on this computer";
    if (why === "unreadable") return "This picture couldn’t be read";
    if (why === "busy") return "This picture has no clear sky. The clock stays in front";
    return "Nothing stands out in this picture. The clock stays in front";
}
