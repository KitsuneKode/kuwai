// @ts-check
import { bytes } from "./sizes.mjs";

export const PROTOCOL = 1;
export const LIMIT = 40;
export const MAX_HITS = 200;
export const MAX_CHIPS = 12;
export const MAX_DUPS = 50;
export const GRID_KINDS = Object.freeze(["image", "screenshot"]);
export const PEEK_BASE = 1073741824;
export const PEEK_LIMIT = 5;
export const PEEK_MORE = 12;
export const PEEK_MIN = 3;
export const URI_SCHEMES = Object.freeze(["voxtype-meeting", "voxtype-dictation"]);
export const PILLS = Object.freeze({ screenshot: "SHOT", meeting: "MEET", dictation: "DICT", note: "NOTE" });
export const KIND_NAMES = Object.freeze({ screenshot: "Screenshot", meeting: "Meeting", dictation: "Dictation", note: "Note" });
/** @type {ReadonlyArray<Scope>} */
export const SCOPES = Object.freeze([
    { id: "all", label: "All", word: "", noun: "items" },
    { id: "files", label: "Files", word: "", noun: "files" },
    { id: "shots", label: "Shots", word: "type:screenshot", noun: "screenshots" },
    { id: "meetings", label: "Meetings", word: "type:meeting", noun: "meetings" },
    { id: "dictation", label: "Dictations", word: "type:dictation", noun: "dictations" },
    { id: "notes", label: "Notes", word: "type:note", noun: "notes" }
]);

/**
 * @typedef {{ id: string, kind: string, label: string, raw: string, span: number[] }} Chip
 * @typedef {{ kind: string, label: string, url: string }} Origin
 * @typedef {{ id: number, path: string, name: string, kind: string, mime: string, size: number, mtime: number,
 *   originLabel: string, origin: Origin | null, field: string, ranges: number[][], thumb: string, snippet: string, score: number,
 *   source: string, onDisk: boolean }} Hit
 * @typedef {{ id: string, label: string, word: string, noun: string }} Scope
 * @typedef {{ op: "hello", version: number, caps: string[] }} HelloEvent
 * @typedef {{ op: "result", id: number, chips: Chip[], hits: Hit[] }} ResultEvent
 * @typedef {{ op: "thumb", id: number, hitId: number, file: string }} ThumbEvent
 * @typedef {{ op: "dups", id: number, path: string, paths: string[] }} DupsEvent
 * @typedef {{ op: "error", id: number, message: string, path: string }} ErrorEvent
 * @typedef {HelloEvent | ResultEvent | ThumbEvent | DupsEvent | ErrorEvent} KuraEvent
 * @typedef {{ folded: Chip[], field: string, cursor: number, changed: boolean }} Folding
 * @typedef {{ path: string, at: number, state: "pending" | "committing" | "completed" | "failed" }} PendingTrash
 */

/** @param {unknown} v @param {number} max @returns {string} */
function str(v, max) {
    if (typeof v !== "string") return "";
    const clean = v.replace(/\u0000/g, "");
    return clean.length > max ? clean.slice(0, max) : clean;
}

/** @param {unknown} v @returns {number} */
function num(v) {
    const n = Number(v);
    return typeof v === "number" && isFinite(n) ? n : 0;
}

/** @param {unknown} v @returns {string} */
export function cleanPath(v) {
    if (typeof v !== "string" || !v.startsWith("/") || v.length > 4096) return "";
    if (/[\u0000\r\n]/.test(v)) return "";
    return v;
}

/** @param {unknown} v @returns {string} */
export function cleanUri(v) {
    if (typeof v !== "string" || v.length > 300) return "";
    const m = /^([a-z][a-z-]*):([A-Za-z0-9._-]{1,200})$/.exec(v);
    return m && URI_SCHEMES.indexOf(m[1]) >= 0 ? v : "";
}

/** @param {unknown} v @returns {number[]} */
function span(v) {
    if (!Array.isArray(v) || v.length !== 2) return [0, 0];
    const s = Math.max(0, Math.floor(num(v[0]))), e = Math.max(0, Math.floor(num(v[1])));
    return e >= s ? [s, e] : [0, 0];
}

/** @param {unknown} v @returns {number[][]} */
function ranges(v) {
    if (!Array.isArray(v)) return [];
    const out = [];
    for (const r of v.slice(0, 64)) {
        const s = span(r);
        if (s[1] > s[0]) out.push(s);
    }
    return out;
}

/** @param {unknown} v @returns {Chip | null} */
export function cleanChip(v) {
    if (!v || typeof v !== "object") return null;
    const c = /** @type {Record<string, unknown>} */ (v);
    const id = str(c.id, 120), raw = str(c.raw, 200);
    if (!id || !raw.trim()) return null;
    return { id, kind: str(c.kind, 40), label: str(c.label, 120) || raw, raw, span: span(c.span) };
}

/** @param {unknown} v @returns {Origin | null} */
function origin(v) {
    if (!v || typeof v !== "object") return null;
    const o = /** @type {Record<string, unknown>} */ (v);
    const label = str(o.label, 80);
    if (!label) return null;
    return { kind: str(o.kind, 40), label, url: str(o.url, 2048) };
}

/** @param {unknown} v @returns {Hit | null} */
export function cleanHit(v) {
    if (!v || typeof v !== "object") return null;
    const h = /** @type {Record<string, unknown>} */ (v);
    const disk = cleanPath(h.path);
    const path = disk || cleanUri(h.path);
    if (!path) return null;
    const m = h.match && typeof h.match === "object" ? /** @type {Record<string, unknown>} */ (h.match) : {};
    const o = origin(h.origin);
    return {
        id: Math.floor(num(h.id)),
        path,
        name: str(h.name, 512) || nameOf(path),
        kind: str(h.kind, 40),
        mime: str(h.mime, 120),
        size: Math.max(0, num(h.size)),
        mtime: Math.max(0, num(h.mtime)),
        originLabel: str(h.origin_label, 80) || (o ? o.label : ""),
        origin: o,
        field: str(m.field, 40),
        ranges: ranges(m.ranges),
        thumb: cleanPath(h.thumb),
        snippet: str(h.snippet, 2000),
        score: num(h.score),
        source: str(h.source, 40) || (disk ? "file" : ""),
        onDisk: !!disk
    };
}

/** @param {unknown} line @returns {KuraEvent | null} */
export function parseLine(line) {
    if (typeof line !== "string" || !line.trim() || line.length > 4000000) return null;
    let d;
    try { d = JSON.parse(line); } catch (e) { return null; }
    if (!d || typeof d !== "object" || Array.isArray(d)) return null;
    if (d.shiori !== undefined || d.kura !== undefined) {
        const caps = Array.isArray(d.caps) ? d.caps.filter(/** @param {unknown} c */ c => typeof c === "string").slice(0, 32) : [];
        return { op: "hello", version: num(d.shiori ?? d.kura), caps };
    }
    const id = Math.floor(num(d.id));
    if (d.op === "error" || ((d.op === "result" || d.op === "dups") && (d.error || d.message))) {
        const message = str(d.error?.message, 120) || str(d.message, 120) || str(d.error, 120);
        const safe = message.trim().replace(/\s+/g, " ");
        return { op: "error", id, path: d.op === "dups" ? cleanPath(d.path) : "",
            message: safe && safe.length <= 60 && !/[/\\]|\bexit (status|code)\b/i.test(safe) ? safe : "The index is unavailable." };
    }
    if (d.op === "result") {
        const chips = [], hits = [];
        for (const c of Array.isArray(d.chips) ? d.chips.slice(0, MAX_CHIPS) : []) { const x = cleanChip(c); if (x) chips.push(x); }
        for (const h of Array.isArray(d.hits) ? d.hits.slice(0, MAX_HITS) : []) { const x = cleanHit(h); if (x) hits.push(x); }
        return { op: "result", id, chips, hits };
    }
    if (d.op === "thumb") {
        const file = cleanPath(d.file);
        return file ? { op: "thumb", id, hitId: Math.floor(num(d.hitId)), file } : null;
    }
    if (d.op === "dups") {
        const path = cleanPath(d.path);
        if (!path) return null;
        const paths = (Array.isArray(d.paths) ? d.paths : []).map(cleanPath).filter(/** @param {string} p */ p => p && p !== path).slice(0, MAX_DUPS);
        return { op: "dups", id, path, paths };
    }
    return null;
}

/** @param {HelloEvent | null} hello @returns {boolean} */
export function speaks(hello) {
    return !!hello && hello.version === PROTOCOL && hello.caps.indexOf("query") >= 0;
}

/** @param {Chip[]} folded @param {string} field @returns {{ text: string, offset: number }} */
export function compose(folded, field) {
    const prefix = (folded || []).map(c => c.raw).join(" ");
    const f = String(field || "");
    if (!prefix) return { text: f, offset: 0 };
    return f ? { text: prefix + " " + f, offset: prefix.length + 1 } : { text: prefix, offset: prefix.length };
}

/** @param {string} id @returns {Scope} */
export function scopeOf(id) {
    return SCOPES.find(s => s.id === (id === "dictations" ? "dictation" : id)) || SCOPES[0];
}

/** @param {string} text @param {string} scope @returns {string} */
export function scoped(text, scope) {
    const word = scopeOf(scope).word;
    const t = String(text || "");
    if (!word) return t;
    return t ? t + " " + word : word;
}

/**
 * @param {number} id @param {Chip[]} folded @param {string} field @param {string[]} removed @param {number} [limit] @param {string} [scope]
 * @returns {string}
 */
export function queryLine(id, folded, field, removed, limit, scope) {
    const filter = scopeOf(scope || "all");
    const text = scoped(compose(folded, field).text, filter.id);
    return JSON.stringify({ op: "query", id, text, scope: filter.id, removed: (removed || []).slice(), limit: limit || LIMIT }) + "\n";
}

/** @param {Hit[]} hits @param {string} scope @returns {Hit[]} */
export function inScope(hits, scope) {
    const all = hits || [];
    const filter = scopeOf(scope);
    if (filter.id === "files") return all.filter(h => h.onDisk && !Object.prototype.hasOwnProperty.call(PILLS, h.kind));
    if (!filter.word) return all;
    const kind = filter.word.slice("type:".length);
    return all.filter(h => h.kind === kind);
}

/** @param {Hit | null} hit @returns {string} */
export function pillOf(hit) {
    return hit ? /** @type {Record<string, string>} */ (PILLS)[hit.kind] || "" : "";
}

/** @param {Hit | null} hit @returns {string} */
export function kindName(hit) {
    return hit ? /** @type {Record<string, string>} */ (KIND_NAMES)[hit.kind] || "" : "";
}

/** @param {Hit | null} hit @returns {string} */
export function copyText(hit) {
    if (!hit) return "";
    return tidySnippet(hit.snippet) || hit.name;
}

/** @param {string} text @param {number} id @param {number} [limit] @returns {string} */
export function peekLine(text, id, limit) {
    const n = Math.max(1, Math.min(PEEK_MORE, Math.floor(limit || PEEK_LIMIT)));
    return queryLine(id, [], String(text || "").trim(), [], n, "all");
}

/** @param {number} id @returns {boolean} */
export function isPeek(id) {
    return id >= PEEK_BASE;
}

/** @param {number} prev @returns {number} */
export function nextPeek(prev) {
    return prev >= PEEK_BASE ? prev + 1 : PEEK_BASE;
}

/** @param {string} path @returns {string} */
export function openedLine(path) {
    return cleanPath(path) || cleanUri(path) ? JSON.stringify({ op: "opened", path }) + "\n" : "";
}

/** @param {number} id @param {string} path @returns {string} */
export function dupsLine(id, path) {
    return cleanPath(path) ? JSON.stringify({ op: "dups", id, path }) + "\n" : "";
}

/** @param {string} text @param {Chip} chip @returns {number[] | null} */
function locate(text, chip) {
    const s = chip.span[0], e = chip.span[1];
    if (e > s && text.slice(s, e).toLowerCase() === chip.raw.toLowerCase()) return [s, e];
    return null;
}

/**
 * @param {Chip[]} chips @param {Chip[]} folded @param {string} field @param {number} cursor
 * @returns {Folding}
 */
export function fold(chips, folded, field, cursor) {
    const was = folded || [];
    const f = String(field || "");
    const at = Math.max(0, Math.min(f.length, Math.floor(cursor)));
    const { text, offset } = compose(was, f);
    const have = new Set(was.map(c => c.id));
    const cuts = [];
    for (const c of chips || []) {
        if (have.has(c.id)) continue;
        const where = locate(text, c);
        if (!where || where[0] < offset) continue;
        const s = where[0] - offset, e = where[1] - offset;
        if (e >= at || !/\s/.test(f.charAt(e))) continue;
        if (s > 0 && !/\s/.test(f.charAt(s - 1))) continue;
        cuts.push({ chip: c, s, e });
    }
    if (!cuts.length) return { folded: was, field: f, cursor: at, changed: false };
    cuts.sort((a, b) => a.s - b.s);
    let out = "", from = 0, moved = 0;
    const added = [];
    for (const cut of cuts) {
        if (cut.s < from) continue;
        let end = cut.e;
        while (end < f.length && /\s/.test(f.charAt(end))) end++;
        out += f.slice(from, cut.s);
        if (cut.s < at) moved += Math.min(end, at) - cut.s;
        from = end;
        added.push({ id: cut.chip.id, kind: cut.chip.kind, label: cut.chip.label, raw: cut.chip.raw, span: [0, 0] });
    }
    out += f.slice(from);
    return { folded: was.concat(added).slice(0, MAX_CHIPS), field: out, cursor: Math.max(0, at - moved), changed: true };
}

/** @param {Chip[]} folded @param {string} field @returns {Folding | null} */
export function unfoldLast(folded, field) {
    const was = folded || [];
    if (!was.length) return null;
    const last = was[was.length - 1];
    const f = String(field || "");
    return { folded: was.slice(0, -1), field: f ? last.raw + " " + f : last.raw, cursor: last.raw.length, changed: true };
}

/** @param {Chip[]} folded @param {string[]} removed @param {string} id @returns {{ folded: Chip[], removed: string[] }} */
export function removeChip(folded, removed, id) {
    const was = removed || [];
    return {
        folded: (folded || []).filter(c => c.id !== id),
        removed: id && was.indexOf(id) < 0 ? was.concat([id]) : was
    };
}

/** @param {Chip[]} folded @param {string} raw @param {string} field @returns {string} */
export function addWord(folded, raw, field) {
    const r = String(raw || "").trim();
    const f = String(field || "");
    if (!r) return f;
    if ((folded || []).some(c => c.raw.toLowerCase() === r.toLowerCase())) return f;
    const lead = f && !/\s$/.test(f) ? f + " " : f;
    return lead + r + " ";
}

/** @param {Chip[]} chips @returns {boolean} */
export function wantsGrid(chips) {
    return (chips || []).some(c => c.kind === "kind" && GRID_KINDS.some(k => c.id === "kind:" + k));
}

/** @param {boolean} auto @param {boolean | null} override @returns {"grid" | "list"} */
export function layout(auto, override) {
    const grid = override === null || override === undefined ? auto : override;
    return grid ? "grid" : "list";
}

/**
 * @param {string} key @param {number} index @param {number} count @param {{ cols?: number, page?: number }} [opts]
 * @returns {number}
 */
export function step(key, index, count, opts) {
    if (count <= 0) return -1;
    const cols = Math.max(1, Math.floor((opts && opts.cols) || 1));
    const page = Math.max(1, Math.floor((opts && opts.page) || 1)) * cols;
    const at = index < 0 ? 0 : Math.min(index, count - 1);
    const clamp = /** @param {number} i */ i => Math.max(0, Math.min(count - 1, i));
    switch (key) {
    case "down": return index < 0 ? 0 : clamp(at + cols);
    case "up": return clamp(at - cols);
    case "right": return clamp(at + 1);
    case "left": return clamp(at - 1);
    case "pagedown": return clamp(at + page);
    case "pageup": return clamp(at - page);
    case "home": return 0;
    case "end": return count - 1;
    }
    return at;
}

/** @param {Record<string, string>} map @param {ThumbEvent} ev @returns {Record<string, string>} */
export function addThumb(map, ev) {
    const was = map || {};
    const key = String(ev.hitId);
    if (was[key] === ev.file) return was;
    const out = Object.assign({}, was);
    out[key] = ev.file;
    return out;
}

/** @param {Hit | null} hit @param {Record<string, string>} map @returns {string} */
export function thumbOf(hit, map) {
    if (!hit) return "";
    return hit.thumb || (map && map[String(hit.id)]) || "";
}

/** @param {Hit[]} hits @param {string} path @returns {number} */
export function indexOfPath(hits, path) {
    for (let i = 0; i < (hits || []).length; i++) if (hits[i].path === path) return i;
    return -1;
}

/** @param {string} path @returns {string} */
export function nameOf(path) {
    const p = String(path || "").replace(/\/+$/, "");
    const cut = p.lastIndexOf("/");
    return cut >= 0 ? p.slice(cut + 1) : p;
}

/** @param {string} path @param {string} home @returns {string} */
export function folderOf(path, home) {
    const p = String(path || "");
    const cut = p.lastIndexOf("/");
    const dir = cut > 0 ? p.slice(0, cut) : "/";
    const h = String(home || "").replace(/\/+$/, "");
    if (h && (dir === h || dir.startsWith(h + "/"))) return "~" + dir.slice(h.length);
    return dir;
}

/** @param {Hit | null} hit @param {string} home @returns {string} */
export function whereOf(hit, home) {
    if (!hit) return "";
    if (hit.onDisk) return folderOf(hit.path, home);
    return kindName(hit) || hit.originLabel;
}

/**
 * @param {Hit} hit @param {string} home @param {number} nowMs
 * @returns {{ kind: "kura", hit: Hit, name: string, sub: string, pill: string, mark: string, onDisk: boolean, thumb: string }}
 */
export function launcherRow(hit, home, nowMs) {
    const parts = [whereOf(hit, home), ageLabel(hit.mtime, nowMs)].filter(x => x);
    return { kind: "kura", hit, name: hit.name, sub: parts.join(" · "), pill: pillOf(hit), mark: iconOf(hit), onDisk: hit.onDisk, thumb: hit.thumb };
}

/** @param {string} query @returns {{ text: string, only: boolean } | null} */
export function peekOf(query) {
    const q = String(query || "");
    const explicit = /^(?:f\s+|\/)/.exec(q);
    if (explicit) return { text: q.slice(explicit[0].length).trim(), only: true };
    const t = q.trim();
    if (t.length < PEEK_MIN || /^[=+!>:;$]/.test(t)) return null;
    return { text: t, only: false };
}

/**
 * @template {{ path?: string, hit?: { path?: string } }} R
 * @param {R[]} kuraRows
 * @param {R[]} fdRows
 * @param {number} maxCount
 * @returns {R[]}
 */
export function mergeFileRows(kuraRows, fdRows, maxCount) {
    const lim = Math.max(0, Math.floor(maxCount || PEEK_LIMIT));
    /** @type {R[]} */
    const out = [];
    /** @type {Record<string, boolean>} */
    const seen = {};
    for (const r of kuraRows || []) {
        if (out.length >= lim) break;
        const p = String((r && r.hit && r.hit.path) || (r && r.path) || "").replace(/\/+$/, "");
        if (p) seen[p] = true;
        out.push(r);
    }
    for (const r of fdRows || []) {
        if (out.length >= lim) break;
        const p = String((r && r.hit && r.hit.path) || (r && r.path) || "").replace(/\/+$/, "");
        if (p && seen[p]) continue;
        if (p) seen[p] = true;
        out.push(r);
    }
    return out;
}

/**
 * @param {string} query
 * @param {number} count
 * @returns {{ kind: "kuraAll", name: string, sub: string, query: string, mark: string } | null}
 */
export function shioriJumpRow(query, count) {
    if (!(count > 0)) return null;
    const q = String(query || "").trim();
    return {
        kind: "kuraAll",
        name: "Open all in Files (Shiori)",
        sub: q ? "Search “" + q + "” in Files" : "Browse all indexed files",
        query: q,
        mark: "files"
    };
}

/** @param {string} path @returns {string} */
export function parentOf(path) {
    const p = String(path || "");
    const cut = p.lastIndexOf("/");
    return cut > 0 ? p.slice(0, cut) : "/";
}

/** @param {number} n @returns {string} */
export function sizeLabel(n) {
    return bytes(n);
}

/** @param {number} mtimeSec @param {number} nowMs @returns {string} */
export function ageLabel(mtimeSec, nowMs) {
    if (!(mtimeSec > 0)) return "";
    const secs = Math.max(0, Math.round(nowMs / 1000 - mtimeSec));
    if (secs < 60) return "Just now";
    const mins = Math.floor(secs / 60);
    if (mins < 60) return mins + " min ago";
    const hours = Math.floor(mins / 60);
    if (hours < 24) return hours + " h ago";
    const days = Math.floor(hours / 24);
    if (days === 1) return "Yesterday";
    if (days < 7) return days + " days ago";
    if (days < 30) { const w = Math.floor(days / 7); return w === 1 ? "Last week" : w + " weeks ago"; }
    if (days < 365) { const m = Math.floor(days / 30); return m <= 1 ? "Last month" : m + " months ago"; }
    const y = Math.floor(days / 365);
    return y === 1 ? "Last year" : y + " years ago";
}

/** @param {string} s @returns {string} */
export function escape(s) {
    return String(s || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

/** @param {string} text @param {number[][]} marks @param {string} color @returns {string} */
export function marked(text, marks, color) {
    const t = String(text || "");
    const rs = (marks || []).filter(r => r[1] > r[0] && r[0] < t.length).slice().sort((a, b) => a[0] - b[0]);
    if (!rs.length) return escape(t);
    const ink = /^#[0-9a-fA-F]{6,8}$/.test(String(color)) ? String(color) : "";
    let out = "", from = 0;
    for (const r of rs) {
        const s = Math.max(from, r[0]), e = Math.min(t.length, r[1]);
        if (e <= s) continue;
        out += escape(t.slice(from, s));
        out += ink ? "<font color=\"" + ink + "\"><b>" + escape(t.slice(s, e)) + "</b></font>" : "<b>" + escape(t.slice(s, e)) + "</b>";
        from = e;
    }
    return out + escape(t.slice(from));
}

/** @param {Hit} hit @returns {number[][]} */
export function snippetMarks(hit) {
    return hit && hit.field !== "name" && hit.field !== "" ? hit.ranges : [];
}

/** @param {string} snippet @returns {string} */
export function tidySnippet(snippet) {
    return String(snippet || "").replace(/[\t\r ]+/g, " ").replace(/\n{3,}/g, "\n\n").trim();
}

/** @param {Hit} hit @returns {string} */
export function iconOf(hit) {
    const k = hit ? hit.kind : "";
    const m = hit ? hit.mime : "";
    if (k === "meeting") return "users-three";
    if (k === "dictation") return "microphone";
    if (k === "note") return "note";
    if (k === "pdf" || m === "application/pdf") return "file-pdf";
    if (k === "image" || k === "screenshot" || m.startsWith("image/")) return "file-image";
    if (k === "video" || m.startsWith("video/")) return "file-video";
    if (k === "audio" || m.startsWith("audio/")) return "file-audio";
    if (k === "archive") return "file-zip";
    if (k === "code") return "file-code";
    if (k === "document" || m.startsWith("text/")) return "file-text";
    if (k === "folder") return "folder";
    return "file";
}

/** @param {PendingTrash[]} pending @param {string} path @param {number} now @returns {PendingTrash[]} */
export function stageTrash(pending, path, now) {
    const p = cleanPath(path);
    if (!p || pending.some(x => x.path === p)) return pending;
    return pending.concat([{ path: p, at: now, state: "pending" }]);
}

/** @param {PendingTrash[]} pending @returns {{ pending: PendingTrash[], restored: string }} */
export function undoTrash(pending) {
    const item = pending.filter(x => x.state === "pending").pop();
    return item ? { pending: pending.filter(x => x !== item), restored: item.path } : { pending, restored: "" };
}

/** @param {PendingTrash[]} pending @param {number} now @param {number} holdMs @returns {{ due: string[], pending: PendingTrash[] }} */
export function dueTrash(pending, now, holdMs) {
    const due = pending.filter(x => x.state === "pending" && (holdMs === 0 || now - x.at >= holdMs));
    return {
        due: due.map(x => x.path),
        pending: pending.map(x => due.includes(x) ? { path: x.path, at: x.at, state: "committing" } : x)
    };
}

/** @param {PendingTrash[]} pending @param {string} path @param {boolean} ok @returns {PendingTrash[]} */
export function finishTrash(pending, path, ok) {
    return pending.map(x => x.path === path && x.state === "committing"
        ? { path: x.path, at: x.at, state: ok ? "completed" : "failed" } : x);
}

/** @param {string[]} caps */
export function forgetOp(caps) {
    return caps.includes("trash") && !caps.includes("forget") ? "trash" : "forget";
}

/** @param {string} path @param {string[]} caps */
export function forgetLine(path, caps) {
    return cleanPath(path) ? JSON.stringify({ op: forgetOp(caps), path }) + "\n" : "";
}

/** @param {Hit[]} hits @param {PendingTrash[]} pending @returns {Hit[]} */
export function shownHits(hits, pending) {
    if (!pending || !pending.length) return hits || [];
    const gone = new Set(pending.filter(x => x.state !== "failed").map(x => x.path));
    return (hits || []).filter(h => !gone.has(h.path));
}

/** @param {string[]} argv0 @param {string} path @returns {string[]} */
export function trashArgv(argv0, path) {
    const p = cleanPath(path);
    return p ? argv0.concat(["trash", "--", p]) : [];
}

/** @param {string} url @param {(u: string) => boolean} safe @returns {string} */
export function originLink(url, safe) {
    const u = String(url || "").trim();
    return u && safe(u) ? u : "";
}
