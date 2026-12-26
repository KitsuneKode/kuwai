import { digitRow } from "../../services/keychord.mjs";

export const SPECIALS = {
    special: { label: "Scratchpad", icon: "stack" },
    notes: { label: "Notes", icon: "note-pencil" },
    console: { label: "Console", icon: "terminal" },
    minimized: { label: "Minimized", icon: "minus-square" },
};

export function shortSpecial(name) {
    return String(name || "").replace(/^special:/, "");
}

export function specialInfo(name) {
    const short = shortSpecial(name);
    return SPECIALS[short] || { label: short.charAt(0).toUpperCase() + short.slice(1), icon: "stack" };
}

export function specialIds(names) {
    const out = {};
    Array.from(new Set((names || []).map(String).filter(n => n.startsWith("special:")))).sort()
        .forEach((n, i) => { out[n] = -(i + 1); });
    return out;
}

export function spaceId(id, name, ids) {
    const n = String(name || "");
    return n.startsWith("special:") ? (ids[n] || -1) : id;
}

export function spaceNumber(id) {
    return ((id - 1) % 10 + 10) % 10 + 1;
}

export function spaceLabel(space) {
    if (!space) return "";
    return space.id > 0 ? String(spaceNumber(space.id)) : specialInfo(space.name).label;
}

export function className(cls) {
    const last = String(cls || "").split(".").filter(Boolean).pop() || "";
    return last ? last.charAt(0).toUpperCase() + last.slice(1) : "";
}

export function matches(rec, query) {
    const terms = String(query || "").trim().toLowerCase().split(/\s+/).filter(Boolean);
    if (!terms.length) return true;
    const hay = [rec.title, rec.cls, rec.initialTitle, rec.app].filter(Boolean).join(" ").toLowerCase();
    return terms.every(t => hay.includes(t));
}

export function spatialOrder(recs) {
    return recs.slice().sort((a, b) =>
        (a.at[0] - b.at[0]) || (a.at[1] - b.at[1]) || (a.floating - b.floating) || String(a.address).localeCompare(String(b.address)));
}

export function stackLevel(rec) {
    return rec.fullscreen ? 2 : rec.floating || rec.pinned ? 1 : 0;
}

export function visibleOn(rec, mon) {
    if (!mon || rec.hidden || !rec.mapped) return false;
    const [x, y] = rec.at, [w, h] = rec.size;
    return x < mon.x + mon.w && x + w > mon.x && y < mon.y + mon.h && y + h > mon.y && w > 0 && h > 0;
}

function boundedSize(rec, fallback) {
    let w = rec.size && rec.size[0] > 0 ? rec.size[0] : fallback.w;
    let h = rec.size && rec.size[1] > 0 ? rec.size[1] : fallback.h;
    if (w / h > 4) h = w / 4;
    if (h / w > 4) w = h / 4;
    return { w, h };
}

function splitRows(items, rows) {
    const total = items.reduce((s, it) => s + it.w, 0);
    const out = [];
    let row = [], run = 0;
    for (let i = 0; i < items.length; i++) {
        const left = items.length - i;
        const rowsLeft = rows - out.length;
        if (row.length && (run + items[i].w / 2 > total * (out.length + 1) / rows || left < rowsLeft)) {
            out.push(row);
            row = [];
        }
        row.push(i);
        run += items[i].w;
    }
    if (row.length) out.push(row);
    return out;
}

export function packRows(recs, W, H, opts) {
    const o = Object.assign({ gapX: 24, gapY: 24, labelH: 24, maxScale: 1, fallback: { w: 16, h: 9 } }, opts || {});
    const items = recs.map(r => boundedSize(r, o.fallback));
    const n = items.length;
    if (!n || W <= 0 || H <= 0) return { rects: [], rows: 0, scale: 0 };
    let best = null;
    for (let r = 1; r <= n; r++) {
        const rows = splitRows(items, r);
        if (rows.length !== r) continue;
        const rowH = rows.map(row => Math.max(...row.map(i => items[i].h)));
        const sx = Math.min(...rows.map(row => (W - o.gapX * (row.length - 1)) / row.reduce((s, i) => s + items[i].w, 0)));
        const sy = (H - o.gapY * (r - 1) - o.labelH * r) / rowH.reduce((s, h) => s + h, 0);
        const scale = Math.min(sx, sy, o.maxScale);
        if (scale > 0 && (!best || scale > best.scale * 1.0001)) best = { rows, rowH, scale };
    }
    if (!best) return { rects: items.map(() => ({ x: 0, y: 0, w: 0, h: 0 })), rows: 0, scale: 0 };
    const s = best.scale;
    const rects = new Array(n);
    const totalH = best.rowH.reduce((a, h) => a + h * s, 0) + o.labelH * best.rows.length + o.gapY * (best.rows.length - 1);
    let y = (H - totalH) / 2;
    best.rows.forEach((row, k) => {
        const width = row.reduce((a, i) => a + items[i].w * s, 0) + o.gapX * (row.length - 1);
        let x = (W - width) / 2;
        for (const i of row) {
            const w = items[i].w * s, h = items[i].h * s;
            rects[i] = { x: Math.round(x), y: Math.round(y + best.rowH[k] * s - h), w: Math.round(w), h: Math.round(h), row: k };
            x += w + o.gapX;
        }
        y += best.rowH[k] * s + o.labelH + o.gapY;
    });
    return { rects, rows: best.rows.length, scale: s };
}

export function neighbour(rects, from, dir) {
    const a = rects[from];
    if (!a) return -1;
    const ax = a.x + a.w / 2, ay = a.y + a.h / 2;
    const horizontal = dir === "left" || dir === "right";
    const sign = dir === "right" || dir === "down" ? 1 : -1;
    let best = -1, bestScore = Infinity;
    rects.forEach((b, i) => {
        if (i === from || !b) return;
        const bx = b.x + b.w / 2, by = b.y + b.h / 2;
        const along = horizontal ? (bx - ax) * sign : (by - ay) * sign;
        if (along <= 1) return;
        const overlap = horizontal
            ? Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y)
            : Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x);
        const across = overlap > 0 ? 0 : Math.abs(horizontal ? by - ay : bx - ax);
        const score = along + 3 * across;
        if (score < bestScore) { bestScore = score; best = i; }
    });
    return best;
}

export function nextFree(ids, base) {
    for (let n = 1; n <= 10; n++) if (ids.indexOf(base + n) < 0) return base + n;
    return base + 10;
}

export function digitOf(scanCode, key) {
    const digit = digitRow(key, scanCode);
    return digit < 0 ? 0 : digit || 10;
}

export function cycleTarget(spaces, windowsOf, viewId, picked, count, d) {
    if (count && picked + d >= 0 && picked + d < count) return { ws: viewId, index: picked + d };
    const ids = spaces.filter(s => s.id > 0).map(s => s.id);
    if (!ids.length) return null;
    const i = Math.max(0, ids.indexOf(viewId));
    for (let k = 1; k <= ids.length; k++) {
        const j = ((i + d * k) % ids.length + ids.length) % ids.length;
        const m = windowsOf(ids[j]);
        if (m) return { ws: ids[j], index: d > 0 ? 0 : m - 1 };
    }
    return null;
}

export function lerp(a, b, p) {
    return a + (b - a) * p;
}

/** @param {unknown} data @returns {{ travel: number } | { speed: number } | { cancelled: true } | null} */
export function swipeOf(data) {
    if (data === "kuwai:overview:cancel") return { cancelled: true };
    const m = /^kuwai:overview:(end:)?(-?\d{1,4}(?:\.\d{1,6})?)$/.exec(String(data || ""));
    if (!m) return null;
    const n = Number(m[2]);
    return m[1] ? { speed: Math.max(-12, Math.min(12, n)) } : { travel: n };
}

/** @param {number} from @param {number} travel */
export function pullAt(from, travel) {
    return Math.max(0, Math.min(1, from + travel));
}

/** @param {number} pull @param {number} speed */
export function staysOpen(pull, speed) {
    return pull + speed * 0.12 > 0.5;
}
