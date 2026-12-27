// @ts-check

/**
 * What was dropped on the notch, and what the shelf can do with it.
 * @typedef {"image" | "pdf" | "file" | "folder"} FileKind
 * @typedef {FileKind | "many" | "none"} DropKind
 */

export const MAX_DROP = 200;
const IMAGE = /\.(png|jpe?g|webp|bmp|gif|tiff?|avif|heic|heif)$/i;
const PDF = /\.pdf$/i;

/** @param {string} s @returns {string} */
function decode(s) {
    try { return decodeURIComponent(s); } catch (e) { return s; }
}

/** @param {unknown} raw @returns {string} */
function pathOf(raw) {
    const s = String(raw === null || raw === undefined ? "" : raw).trim();
    if (!s || s.startsWith("#")) return "";
    let p = "";
    const m = /^file:\/\/(localhost)?(\/.*)$/i.exec(s);
    if (m) p = decode(m[2]);
    else if (s.startsWith("/")) p = s;
    else return "";
    if (p.indexOf("\0") >= 0 || /[\r\n]/.test(p)) return "";
    return p.replace(/\/{2,}/g, "/");
}

/**
 * Every file in a drop, as absolute paths: the drop's URLs, then any in its
 * text (a text/uri-list, one per line), decoded, each once, at most MAX_DROP.
 * @param {unknown} urls @param {unknown} [text] @returns {string[]}
 */
export function parseDrop(urls, text) {
    const raw = [];
    if (Array.isArray(urls)) for (const u of urls) raw.push(u);
    else if (urls) raw.push(urls);
    if (typeof text === "string" && text) for (const line of text.split(/\r?\n/)) raw.push(line);
    const out = [];
    const seen = new Set();
    for (const r of raw) {
        const p = pathOf(r);
        if (!p) continue;
        const key = p.length > 1 ? p.replace(/\/$/, "") : p;
        if (seen.has(key)) continue;
        seen.add(key);
        out.push(p);
        if (out.length >= MAX_DROP) break;
    }
    return out;
}

/**
 * @param {string} path @param {(p: string) => boolean} [isDir] @returns {FileKind}
 */
export function kindOf(path, isDir) {
    const p = String(path || "");
    if (p.endsWith("/") || (isDir && isDir(p))) return "folder";
    if (PDF.test(p)) return "pdf";
    if (IMAGE.test(p)) return "image";
    return "file";
}

/**
 * The drop as one kind: its one file's, or "many".
 * @param {string[]} paths @param {(p: string) => boolean} [isDir] @returns {DropKind}
 */
export function classify(paths, isDir) {
    const list = Array.isArray(paths) ? paths : [];
    if (!list.length) return "none";
    return list.length > 1 ? "many" : kindOf(list[0], isDir);
}

/**
 * The files whose text can be copied (images and PDFs).
 * @param {string[]} paths @returns {string[]}
 */
export function readable(paths) {
    return (Array.isArray(paths) ? paths : []).filter(p => { const k = kindOf(p); return k === "image" || k === "pdf"; });
}

/** @param {string} path @returns {string} */
export function nameOf(path) {
    const p = String(path || "").replace(/\/+$/, "");
    return p.slice(p.lastIndexOf("/") + 1) || p;
}

/**
 * What the shelf calls the drop: the file's name, or how many.
 * @param {string[]} paths @returns {string}
 */
export function title(paths) {
    const list = Array.isArray(paths) ? paths : [];
    if (!list.length) return "";
    if (list.length === 1) return nameOf(list[0]);
    const kinds = new Set(list.map(p => kindOf(p)));
    const noun = kinds.size === 1 && kinds.has("image") ? "images" : kinds.size === 1 && kinds.has("pdf") ? "PDFs" : kinds.size === 1 && kinds.has("folder") ? "folders" : "files";
    return list.length + " " + noun;
}

/** @param {string} name @returns {string} */
export function brief(name) {
    const letters = Array.from(String(name || "").replace(/\s+/g, " "));
    return letters.length <= 64 ? letters.join("") : letters.slice(0, 40).join("") + "…" + letters.slice(-20).join("");
}

/**
 * The files as a text/uri-list (what a file manager pastes).
 * @param {string[]} paths @returns {string}
 */
export function uriList(paths) {
    return (Array.isArray(paths) ? paths : []).map(p => "file://" + String(p).split("/").map(encodeURIComponent).join("/")).join("\r\n") + "\r\n";
}

/**
 * The first lines of what was read, for the preview.
 * @param {string} text @param {number} [lines] @returns {string}
 */
export function preview(text, lines = 3) {
    return String(text || "").split(/\r?\n/).map(l => l.replace(/\s+$/, "")).filter(l => l.trim() !== "").slice(0, lines).join("\n");
}

/**
 * Kept files after a drop: the new ones after those already kept, each once, at most MAX_DROP (the oldest go).
 * @param {string[]} kept @param {string[]} added @returns {string[]}
 */
export function keep(kept, added) {
    const out = [];
    for (const p of [...(kept || []), ...(added || [])]) if (out.indexOf(p) < 0) out.push(p);
    return out.slice(-MAX_DROP);
}

/** @param {string} path @returns {string} */
export function parentDir(path) {
    const p = String(path || "").replace(/\/+$/, "");
    if (!p || p.indexOf("/") !== 0) return "";
    const slash = p.lastIndexOf("/");
    return slash <= 0 ? "/" : p.slice(0, slash);
}

/** @param {string[]} paths @param {number} [limit] @returns {string[]} */
export function revealDirs(paths, limit = 3) {
    const out = [];
    const seen = new Set();
    for (const p of Array.isArray(paths) ? paths : []) {
        const dir = parentDir(p);
        if (!dir || seen.has(dir)) continue;
        seen.add(dir);
        out.push(dir);
        if (out.length >= limit) break;
    }
    return out;
}

/** @param {string[]} paths @returns {string} */
export function pathsText(paths) {
    return (Array.isArray(paths) ? paths : []).join("\n");
}

/** @param {unknown[]} urls @param {string} text */
export function offer(urls, text) {
    const list = Array.from(urls || [], String);
    const files = list.filter(u => /^file:\/\/(?:localhost)?\//i.test(u));
    if (files.length) {
        const paths = parseDrop(files, "");
        if (files.length > MAX_DROP || paths.length !== list.length) return null;
        return { paths, text: "" };
    }
    const value = list.length ? list.join("\n") : String(text || "");
    return value.trim() && value.length <= 65536 ? { paths: [], text: value } : null;
}

/** @param {string} state @param {string} next */
export function phoneStep(state, next) {
    const edges = {
        selected: ["trust", "trusted"], trusted: ["picker", "finding", "waiting"],
        loading: ["selected", "trusted", "trust", "kept", "choose", "forgot", "options", "changed", "offline", "listening"],
        trust: ["trust", "scan", "listening", "picker", "finding", "pair", "waiting", "requested", "battery", "plugins"],
        picker: ["finding", "waiting"], finding: ["waiting", "blocked"], blocked: ["blocked", "finding"], plugins: ["changed"], listening: ["listening", "ask", "receiving"],
        pair: ["verify"], verify: ["waiting", "changed"], waiting: ["pin", "sending"],
        pin: ["waiting"], scan: ["ask", "allow"], ask: ["receiving", "listening"],
        allow: ["sending"], sending: ["sending", "done"], receiving: ["receiving", "done"]
    };
    if (!(state in edges)) return false;
    if (next === "failed") return true;
    if (next === "refused") return ["verify", "waiting", "ask", "allow"].includes(state);
    return edges[/** @type {keyof typeof edges} */ (state)].includes(next);
}
