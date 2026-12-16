// @ts-check

export const INBOX = "inbox.md";
const TASK = /^(\s*)([-*+])\s\[([ xX])\]\s?(.*)$/;
const BULLET = /^(\s*)([-*+])\s(.*)$/;
const PUNCT = /[\u0000-\u002c\u002e\u002f\u003a-\u0040\u005b-\u005e\u0060\u007b-\u00bf\u00d7\u00f7\u2000-\u206f\u2190-\u2bff\u3000-\u303f\ufe30-\ufe4f\uff00-\uff0f\uff1a-\uff20\uff3b-\uff40\uff5b-\uff65\ufff0-\uffff]+/g;

/** @param {Date} d */
export function dayName(d) {
    const p = (/** @type {number} */ n) => String(n).padStart(2, "0");
    return d.getFullYear() + "-" + p(d.getMonth() + 1) + "-" + p(d.getDate()) + ".md";
}

/** @param {unknown} name */
export function slug(name) {
    let s = String(name || "");
    if (typeof s.normalize === "function") s = s.normalize("NFKC");
    s = s.trim().replace(/\.md$/i, "").toLowerCase();
    s = s.replace(PUNCT, " ").replace(/[\s_-]+/g, "-").replace(/^-+|-+$/g, "");
    s = Array.from(s).slice(0, 64).join("").replace(/-+$/, "");
    return s || "untitled";
}

/** @param {string} base @param {string[]} taken */
export function freeName(base, taken) {
    const have = new Set(taken.map(t => t.toLowerCase()));
    if (!have.has(base + ".md")) return base + ".md";
    for (let i = 2; i < 1000; i++)
        if (!have.has(base + "-" + i + ".md")) return base + "-" + i + ".md";
    return base + "-" + Date.now() + ".md";
}

/** @param {unknown} name */
export function safeName(name) {
    const n = String(name || "");
    return /^[^/\\\0]+\.md$/i.test(n) && !n.startsWith(".") && n !== ".md" && !n.includes("..");
}

/** @param {string} dir @param {unknown} path */
export function inside(dir, path) {
    const p = String(path || ""), d = String(dir || "").replace(/\/+$/, "");
    if (!d || !p.startsWith(d + "/")) return false;
    return safeName(p.slice(d.length + 1));
}

/** @param {string} name @param {Date} now */
export function titleOf(name, now) {
    if (name === INBOX) return "Inbox";
    if (name === dayName(now)) return "Today";
    const stem = name.replace(/\.md$/i, "");
    if (/^\d{4}-\d{2}-\d{2}$/.test(stem)) return stem;
    const words = stem.replace(/[-_]+/g, " ").trim();
    return words ? words.charAt(0).toUpperCase() + words.slice(1) : stem;
}

/** @param {string} listing @param {string} dir @param {Date} now */
export function parseListing(listing, dir, now) {
    const d = String(dir || "").replace(/\/+$/, "");
    const today = dayName(now);
    /** @type {Map<string, number>} */
    const seen = new Map();
    for (const line of String(listing || "").split("\n")) {
        const tab = line.indexOf("\t");
        if (tab < 0) continue;
        const name = line.slice(tab + 1);
        const parts = name.split("/");
        if (!safeName(parts.pop()) || !parts.every(safeFolder)) continue;
        seen.set(name, Math.round(parseFloat(line.slice(0, tab)) * 1000) || 0);
    }
    const make = (/** @type {string} */ name) => ({
        name, path: d + "/" + name, title: titleOf(name.slice(name.lastIndexOf("/") + 1), now), mtime: seen.get(name) || 0,
        exists: seen.has(name), isInbox: name === INBOX, isToday: name === today
    });
    const rest = [...seen.keys()].filter(n => n !== INBOX && n !== today).map(make)
        .sort((a, b) => b.mtime - a.mtime || a.name.localeCompare(b.name));
    return [make(INBOX), make(today), ...rest];
}

/** @param {{ title: string, name: string }[]} list @param {string} query */
export function filterNotes(list, query, matches = new Set()) {
    const q = String(query || "").trim().toLowerCase();
    if (!q) return list;
    return list.filter(n => matches.has(n.name) || n.title.toLowerCase().includes(q) || n.name.toLowerCase().includes(q));
}

/** @param {string} text @param {number} at */
function lineAt(text, at) {
    const pos = Math.max(0, Math.min(text.length, at | 0));
    const start = text.lastIndexOf("\n", pos - 1) + 1;
    const nl = text.indexOf("\n", pos);
    return { start, end: nl < 0 ? text.length : nl };
}

/** @param {string} text @param {number} cursor */
export function toggleChecklist(text, cursor) {
    const s = String(text || "");
    const { start, end } = lineAt(s, cursor);
    const line = s.slice(start, end);
    const offset = cursor - start;
    let next;
    let m = TASK.exec(line);
    if (m) next = m[1] + m[4];
    else if ((m = BULLET.exec(line))) next = m[1] + "- [ ] " + m[3];
    else {
        const lead = (/^\s*/.exec(line) || [""])[0];
        next = lead + "- [ ] " + line.slice(lead.length);
    }
    const delta = next.length - line.length;
    return { text: s.slice(0, start) + next + s.slice(end), start, end, line: next, cursor: Math.max(start, Math.min(start + next.length, start + offset + delta)) };
}

/** @param {string} text */
export function tasks(text) {
    const out = [];
    const lines = String(text || "").split("\n");
    let fence = false;
    for (let i = 0; i < lines.length; i++) {
        if (/^\s*(```|~~~)/.test(lines[i])) { fence = !fence; continue; }
        if (fence) continue;
        const m = TASK.exec(lines[i]);
        if (m) out.push({ line: i, done: m[3] !== " ", label: m[4].trim() || "Untitled task" });
    }
    return out;
}

/** @param {string} text @param {number} line */
export function flipTask(text, line) {
    const lines = String(text || "").split("\n");
    const m = TASK.exec(lines[line] === undefined ? "" : lines[line]);
    if (!m) return String(text || "");
    const box = m[3] === " " ? "x" : " ";
    lines[line] = lines[line].replace(/\[([ xX])\]/, "[" + box + "]");
    return lines.join("\n");
}

/** @param {number} ms @param {Date} now */
export function ago(ms, now) {
    if (!ms) return "";
    const s = Math.max(0, (now.getTime() - ms) / 1000);
    if (s < 60) return "Just now";
    if (s < 3600) return Math.floor(s / 60) + " min ago";
    if (s < 86400) return Math.floor(s / 3600) + " h ago";
    const days = Math.floor(s / 86400);
    return days === 1 ? "Yesterday" : days + " days ago";
}

export function safeFolder(name = "") {
    return !!name && !name.startsWith(".") && !name.includes("..") && !/[/\\\x00-\x1f\x7f]/.test(name);
}
