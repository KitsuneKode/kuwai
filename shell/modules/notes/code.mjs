// @ts-check

/** @typedef {{ name: string, html: string, image: string }} Shade */
/** @typedef {{ map: Map<string, Shade>, chars: number, most: number, mostChars: number }} Store */
/** @typedef {{ key: string, lang: string, text: string }} Ask */

export const LIMIT = 60000;
export const BATCH = 24;
export const BATCH_CHARS = 200000;

const NAMES = {
    bash: "Bash", sh: "Shell", shell: "Shell", zsh: "Zsh", fish: "Fish", console: "Console", ps1: "PowerShell", powershell: "PowerShell",
    py: "Python", python: "Python", python3: "Python", js: "JavaScript", javascript: "JavaScript", mjs: "JavaScript", jsx: "JSX",
    ts: "TypeScript", typescript: "TypeScript", tsx: "TSX", json: "JSON", jsonc: "JSON", yaml: "YAML", yml: "YAML", toml: "TOML",
    ini: "INI", rust: "Rust", rs: "Rust", go: "Go", golang: "Go", c: "C", h: "C", cpp: "C++", "c++": "C++", cc: "C++", cs: "C#",
    csharp: "C#", java: "Java", kotlin: "Kotlin", kt: "Kotlin", swift: "Swift", rb: "Ruby", ruby: "Ruby", php: "PHP", lua: "Lua",
    qml: "QML", sql: "SQL", html: "HTML", xml: "XML", svg: "SVG", css: "CSS", scss: "SCSS", diff: "Diff", patch: "Diff",
    md: "Markdown", markdown: "Markdown", mermaid: "Mermaid", mmd: "Mermaid", dockerfile: "Dockerfile", docker: "Dockerfile",
    nix: "Nix", make: "Makefile", makefile: "Makefile", hs: "Haskell", haskell: "Haskell", zig: "Zig", dart: "Dart",
    ex: "Elixir", elixir: "Elixir", r: "R", text: "Text", txt: "Text", plain: "Text", plaintext: "Text", glsl: "GLSL", vim: "Vim script",
};

/** @param {unknown} lang */
export function isMermaid(lang) {
    const l = String(lang || "").trim().toLowerCase();
    return l === "mermaid" || l === "mmd";
}

/**
 * The block's label: the fence's language by its usual name, or what the highlighter guessed.
 * @param {unknown} lang @param {unknown} [guessed]
 */
export function label(lang, guessed) {
    const l = String(lang || "").trim();
    if (l) {
        const known = /** @type {Record<string, string>} */ (NAMES)[l.toLowerCase()];
        return known || (l.length > 24 ? l.slice(0, 23) + "…" : l);
    }
    return String(guessed || "");
}

/**
 * The text the highlighter is given: the block's inner lines without carriage returns.
 * @param {string} body
 */
export function source(body) {
    return String(body || "").replace(/\r/g, "");
}

/**
 * A short key for lang + text (53-bit hash and the length).
 * @param {unknown} lang @param {unknown} text
 */
export function keyOf(lang, text) {
    const s = String(lang || "").trim().toLowerCase() + "\u0000" + String(text || "");
    let h1 = 0xdeadbeef, h2 = 0x41c6ce57;
    for (let i = 0; i < s.length; i++) {
        const c = s.charCodeAt(i);
        h1 = Math.imul(h1 ^ c, 2654435761);
        h2 = Math.imul(h2 ^ c, 1597334677);
    }
    h1 = Math.imul(h1 ^ (h1 >>> 16), 2246822507) ^ Math.imul(h2 ^ (h2 >>> 13), 3266489909);
    h2 = Math.imul(h2 ^ (h2 >>> 16), 2246822507) ^ Math.imul(h1 ^ (h1 >>> 13), 3266489909);
    return (4294967296 * (2097151 & h2) + (h1 >>> 0)).toString(36) + ":" + s.length.toString(36);
}

/**
 * @param {number} [most] @param {number} [mostChars]
 * @returns {Store}
 */
export function store(most, mostChars) {
    return { map: new Map(), chars: 0, most: most || 300, mostChars: mostChars || 2000000 };
}

/** @param {Shade} v */
function weigh(v) {
    return v.html.length + v.image.length + v.name.length;
}

/** @param {Store} s @param {string} key @returns {Shade | null} */
export function get(s, key) {
    const v = s.map.get(key);
    if (v === undefined) return null;
    s.map.delete(key);
    s.map.set(key, v);
    return v;
}

/** @param {Store} s @param {string} key */
export function has(s, key) {
    return s.map.has(key);
}

/** @param {Store} s @param {string} key @param {Partial<Shade>} value @returns {Shade} */
export function put(s, key, value) {
    const old = s.map.get(key);
    if (old !== undefined) {
        s.chars -= weigh(old);
        s.map.delete(key);
    }
    /** @type {Shade} */
    const v = { name: String(value.name || (old && old.name) || ""), html: String(value.html !== undefined ? value.html : (old && old.html) || ""), image: String(value.image || (old && old.image) || "") };
    s.map.set(key, v);
    s.chars += weigh(v);
    while (s.map.size > 1 && (s.map.size > s.most || s.chars > s.mostChars)) {
        const first = s.map.keys().next().value;
        if (first === undefined || first === key) break;
        const gone = s.map.get(first);
        if (gone) s.chars -= weigh(gone);
        s.map.delete(first);
    }
    return v;
}

/**
 * The next helper run's share of the queue: at most `most` blocks and about `chars` characters, first come first.
 * @param {Ask[]} queue @param {number} [most] @param {number} [chars]
 * @returns {{ take: Ask[], rest: Ask[] }}
 */
export function batch(queue, most, chars) {
    const n = most || BATCH, room = chars || BATCH_CHARS;
    const take = [];
    let used = 0;
    let k = 0;
    for (; k < queue.length && take.length < n; k++) {
        const len = queue[k].text.length;
        if (take.length && used + len > room) break;
        take.push(queue[k]);
        used += len;
    }
    return { take, rest: queue.slice(k) };
}

/**
 * Highlighted HTML is accepted only as escaped text in coloured spans and line breaks.
 * @param {unknown} html
 */
export function safe(html) {
    const s = String(html === undefined || html === null ? "" : html);
    const rest = s.replace(/<span style="color:#[0-9a-f]{6}">|<\/span>|<br>/g, "");
    if (/[<>]/.test(rest)) return false;
    if (/&(?!(?:amp|lt|gt|quot|#x27|#39);)/.test(rest)) return false;
    const tag = /<span style="color:#[0-9a-f]{6}">|<\/span>/g;
    let depth = 0, m;
    while ((m = tag.exec(s)) !== null) {
        depth += m[0] === "</span>" ? -1 : 1;
        if (depth < 0 || depth > 1) return false;
    }
    return depth === 0;
}

/**
 * The characters a highlighted block shows, so it can be checked against the block it is for.
 * @param {string} html
 */
export function shownText(html) {
    return String(html).replace(/<br>/g, "\n").replace(/<[^>]*>/g, "")
        .replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, "\"").replace(/&#x27;|&#39;/g, "'").replace(/&amp;/g, "&");
}

/**
 * One line of the helper's answer, checked. An image is only a PNG path; HTML only what `safe` allows.
 * @param {string} line
 * @returns {{ id: string, name?: string, html?: string, image?: string } | null}
 */
export function reply(line) {
    let r;
    try { r = JSON.parse(line); } catch (e) { return null; }
    if (!r || typeof r !== "object" || typeof r.id !== "string") return null;
    /** @type {{ id: string, name?: string, html?: string, image?: string }} */
    const out = { id: r.id };
    if (typeof r.name === "string") out.name = r.name.slice(0, 40);
    if (typeof r.html === "string") out.html = safe(r.html) ? r.html : "";
    if (typeof r.image === "string" && /^\/[^\n]*\.png$/.test(r.image) && r.image.indexOf("/../") < 0) out.image = r.image;
    return out;
}

/**
 * The request lines for one helper run.
 * @param {{ id: string, lang: string, text: string }[]} asks
 */
export function requests(asks) {
    return asks.map(a => JSON.stringify({ id: a.id, lang: a.lang, text: a.text })).join("\n") + "\n";
}

/**
 * The block's rich text with the highlighter's spans, the plain block's map still true (same characters).
 * @param {string} html
 */
export function wrap(html) {
    return "<span style=\"white-space:pre-wrap\">" + html + "</span>";
}
