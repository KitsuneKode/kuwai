// @ts-check

/** @typedef {{ raw: string, eol: string }} Row */
/** @typedef {{ kind: string, level: number, indent: string, depth: number, marker: string, done: boolean, lead: number, start: number, body: string, lang: string, closed: boolean }} Info */
/** @typedef {{ link?: string, code?: string, bold?: string, mono?: string, faint?: string }} Ink */

const FENCE = /^ {0,3}(`{3,}|~{3,})([^`]*)$/;
const HEADING = /^ {0,3}(#{1,6})(?:[ \t]+|$)/;
const TASK = /^([ \t]*)([-*+]|\d{1,9}[.)])[ \t]+\[([ xX])\](?:[ \t]+|$)/;
const NUMBERED = /^([ \t]*)(\d{1,9})([.)])[ \t]+/;
const BULLET = /^([ \t]*)([-*+])[ \t]+/;
const DIVIDER = /^ {0,3}([-*_])(?:[ \t]*\1){2,}[ \t]*$/;
const QUOTE = /^ {0,3}>[ \t]?/;
const TABLE_ROW = /^ {0,3}\|/;
const TABLE_RULE = /^ {0,3}\|?[ \t]*:?-+:?[ \t]*(?:\|[ \t]*:?-+:?[ \t]*)*\|?[ \t]*$/;
const BOX = /^([ \t]*)\[ ?\][ \t]/;
const LIST_KINDS = ["bullet", "numbered", "task"];
const PLAIN_LIMIT = 4000;
const WORD = /[0-9A-Za-z\u00aa\u00b5\u00ba\u00c0-\u00d6\u00d8-\u00f6\u00f8-\u02ff\u0370-\u1fff\u2070-\u218f\u2c00-\u2fef\u3040-\ud7ff\uf900-\ufdcf\ufdf0-\ufffd]/;
const QUERY = /^[0-9A-Za-z\u00c0-\u02ff\u0370-\u1fff\u3040-\ud7ff\uf900-\ufffd]{0,20}$/;

export const MENU = [
    { kind: "paragraph", label: "Text", icon: "text-t", words: "text paragraph plain" },
    { kind: "h1", label: "Heading 1", icon: "text-h-one", words: "heading title h1 big" },
    { kind: "h2", label: "Heading 2", icon: "text-h-two", words: "heading subtitle h2" },
    { kind: "h3", label: "Heading 3", icon: "text-h-three", words: "heading h3 small" },
    { kind: "bullet", label: "Bulleted list", icon: "list-bullets", words: "bullet list unordered" },
    { kind: "numbered", label: "Numbered list", icon: "list-numbers", words: "numbered list ordered" },
    { kind: "task", label: "Checklist", icon: "check-square", words: "checklist todo task checkbox" },
    { kind: "quote", label: "Quote", icon: "quotes", words: "quote blockquote citation" },
    { kind: "code", label: "Code", icon: "code", words: "code fence snippet" },
    { kind: "divider", label: "Divider", icon: "minus", words: "divider rule line separator" },
];

/** @param {string} s */
function columns(s) {
    let n = 0;
    for (const c of s) n += c === "\t" ? 4 - (n % 4) : 1;
    return n;
}

/** @param {string} line */
function fenceOf(line) {
    const m = FENCE.exec(line);
    return m ? { char: m[1][0], size: m[1].length, info: m[2].trim() } : null;
}

/** @param {string} line @param {{ char: string, size: number }} open */
function closes(line, open) {
    const m = /^ {0,3}(`{3,}|~{3,})[ \t]*$/.exec(line);
    return !!m && m[1][0] === open.char && m[1].length >= open.size;
}

/** @param {string[]} lines */
function joinRows(lines) {
    if (lines.every(l => l.endsWith("\r"))) return { raw: lines.map(l => l.slice(0, -1)).join("\n"), eol: "\r" };
    return { raw: lines.join("\n"), eol: "" };
}

/** @param {unknown} text @returns {Row[]} */
export function parse(text) {
    const lines = String(text === undefined || text === null ? "" : text).split("\n");
    /** @type {Row[]} */
    const out = [];
    let i = 0;
    while (i < lines.length) {
        const bare = lines[i].endsWith("\r") ? lines[i].slice(0, -1) : lines[i];
        const fence = fenceOf(bare);
        if (fence) {
            let j = i + 1;
            while (j < lines.length && !closes(lines[j].replace(/\r$/, ""), fence)) j++;
            const end = Math.min(j, lines.length - 1);
            out.push(joinRows(lines.slice(i, end + 1)));
            i = end + 1;
            continue;
        }
        if (TABLE_ROW.test(bare) && i + 1 < lines.length && TABLE_RULE.test(lines[i + 1].replace(/\r$/, ""))) {
            let j = i + 2;
            while (j < lines.length && TABLE_ROW.test(lines[j])) j++;
            out.push(joinRows(lines.slice(i, j)));
            i = j;
            continue;
        }
        out.push(joinRows([lines[i]]));
        i++;
    }
    return out;
}

/** @param {Row[]} rows */
export function serialise(rows) {
    const parts = new Array(rows.length);
    for (let i = 0; i < rows.length; i++) {
        const r = rows[i];
        parts[i] = r.eol ? r.raw.split("\n").join(r.eol + "\n") + r.eol : r.raw;
    }
    return parts.join("\n");
}

/** @param {string} kind @param {Partial<Info>} rest @returns {Info} */
function info(kind, rest) {
    return Object.assign({ kind, level: 0, indent: "", depth: 0, marker: "", done: false, lead: 0, start: 0, body: "", lang: "", closed: false }, rest);
}

/** @param {unknown} raw @returns {Info} */
export function classify(raw) {
    const s = String(raw || "");
    const nl = s.indexOf("\n");
    const first = nl < 0 ? s : s.slice(0, nl);
    const fence = fenceOf(first);
    if (fence) {
        const lines = s.split("\n");
        const closed = lines.length > 1 && closes(lines[lines.length - 1].replace(/\r$/, ""), fence);
        const inner = lines.slice(1, closed ? -1 : undefined).join("\n");
        return info("code", { start: first.length + 1, body: inner, lang: fence.info.split(/\s+/)[0] || "", closed });
    }
    if (nl >= 0 && TABLE_ROW.test(first)) return info("table", { body: s });
    if (nl >= 0) return info("paragraph", { body: s });
    if (s.trim() === "") return info("blank", { body: s });
    let m = HEADING.exec(s);
    if (m) {
        const body = s.slice(m[0].length).replace(/[ \t]+#+[ \t]*$/, "").replace(/^#+[ \t]*$/, "");
        return info("heading", { level: m[1].length, start: m[0].length, body });
    }
    if (DIVIDER.test(s)) return info("divider", {});
    m = TASK.exec(s);
    if (m) return info("task", { indent: m[1], depth: depthOf(m[1]), marker: m[2], done: m[3] !== " ", lead: m[0].length, start: m[0].length, body: s.slice(m[0].length) });
    m = NUMBERED.exec(s);
    if (m) return info("numbered", { indent: m[1], depth: depthOf(m[1]), marker: m[2] + m[3], lead: m[0].length, start: m[0].length, body: s.slice(m[0].length) });
    m = BULLET.exec(s);
    if (m) return info("bullet", { indent: m[1], depth: depthOf(m[1]), marker: m[2], lead: m[0].length, start: m[0].length, body: s.slice(m[0].length) });
    m = QUOTE.exec(s);
    if (m) {
        let at = m[0].length, depth = 1, q;
        while ((q = /^>[ \t]?/.exec(s.slice(at)))) { at += q[0].length; depth++; }
        return info("quote", { depth, start: at, body: s.slice(at) });
    }
    return info("paragraph", { body: s });
}

/** @param {string} indent */
function depthOf(indent) {
    return Math.min(6, Math.floor(columns(indent) / 2));
}

/** @param {string} kind */
export function isList(kind) {
    return LIST_KINDS.indexOf(kind) >= 0;
}

/** @param {string} kind */
export function multiline(kind) {
    return kind === "code" || kind === "table";
}

/** @param {string} s */
export function escape(s) {
    return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

/** @param {string} s */
function attr(s) {
    return escape(s).replace(/'/g, "&#39;");
}

/** @param {string} c */
function blankAt(c) {
    return c === undefined || c === "" || /\s/.test(c);
}

/** @param {string} c */
function wordAt(c) {
    return c !== undefined && c !== "" && WORD.test(c);
}

/**
 * @param {string} s @param {number} from @param {string} mark
 * @returns {number}
 */
function closer(s, from, mark) {
    let at = from;
    while (at < s.length) {
        const k = s.indexOf(mark, at);
        if (k < 0) return -1;
        if (k > from && !blankAt(s[k - 1]) && s[k - 1] !== "\\") {
            if (mark[0] === "_" && wordAt(s[k + mark.length])) { at = k + 1; continue; }
            if (mark.length === 1 && s[k + 1] === mark) { at = k + 2; continue; }
            return k;
        }
        at = k + 1;
    }
    return -1;
}

/**
 * @param {string} s @param {number} from @param {number} to @param {Ink} ink
 * @param {{ html: string[], map: number[] }} out
 */
function inline(s, from, to, ink, out) {
    let i = from;
    const put = (/** @type {string} */ ch, /** @type {number} */ at) => { out.html.push(escape(ch)); out.map.push(at); };
    while (i < to) {
        const c = s[i];
        if (c === "\\" && i + 1 < to && /[!-/:-@[-`{-~]/.test(s[i + 1])) { put(s[i + 1], i + 1); i += 2; continue; }
        if (c === "`") {
            let n = 1;
            while (s[i + n] === "`") n++;
            const tick = "`".repeat(n);
            const end = s.indexOf(tick, i + n);
            if (end >= 0 && end + n <= to && s[end + n] !== "`") {
                out.html.push("<span style=\"font-family:'" + attr(ink.mono || "monospace") + "';" + (ink.code ? " background-color:" + ink.code + ";" : "") + "\">");
                for (let k = i + n; k < end; k++) put(s[k], k);
                out.html.push("</span>");
                i = end + n;
                continue;
            }
            for (let k = 0; k < n; k++) put("`", i + k);
            i += n;
            continue;
        }
        if (c === "!" && s[i + 1] === "[") {
            const link = linkAt(s, i + 1, to);
            if (link) {
                out.html.push("<i" + (ink.faint ? " style=\"color:" + ink.faint + "\"" : "") + ">");
                inline(s, i + 2, link.textEnd, ink, out);
                out.html.push("</i>");
                i = link.end;
                continue;
            }
        }
        if (c === "[") {
            const link = linkAt(s, i, to);
            if (link) {
                out.html.push("<a href=\"" + attr(link.url) + "\" style=\"" + (ink.link ? "color:" + ink.link + "; " : "") + "text-decoration:none\">");
                inline(s, i + 1, link.textEnd, ink, out);
                out.html.push("</a>");
                i = link.end;
                continue;
            }
        }
        if (c === "<") {
            const m = /^<((?:https?|mailto):[^\s<>]+)>/i.exec(s.slice(i, to));
            if (m) {
                out.html.push("<a href=\"" + attr(m[1]) + "\" style=\"" + (ink.link ? "color:" + ink.link + "; " : "") + "text-decoration:none\">");
                for (let k = i + 1; k < i + 1 + m[1].length; k++) put(s[k], k);
                out.html.push("</a>");
                i += m[0].length;
                continue;
            }
        }
        if ((c === "h" || c === "H") && !wordAt(s[i - 1])) {
            const m = /^https?:\/\/[^\s<>]+/i.exec(s.slice(i, to));
            if (m) {
                const url = m[0].replace(/[).,;:!?'"\]]+$/, "");
                out.html.push("<a href=\"" + attr(url) + "\" style=\"" + (ink.link ? "color:" + ink.link + "; " : "") + "text-decoration:none\">");
                for (let k = i; k < i + url.length; k++) put(s[k], k);
                out.html.push("</a>");
                i += url.length;
                continue;
            }
        }
        const pair = s.slice(i, i + 2);
        if ((pair === "**" || pair === "__" || pair === "~~") && !blankAt(s[i + 2]) && !(pair === "__" && wordAt(s[i - 1]))) {
            const end = closer(s, i + 2, pair);
            if (end >= 0 && end + 2 <= to) {
                const open = pair === "~~" ? "<s>" : "<span style=\"" + (ink.bold ? "font-family:'" + attr(ink.bold) + "'; " : "") + "font-weight:700\">";
                out.html.push(open);
                inline(s, i + 2, end, ink, out);
                out.html.push(pair === "~~" ? "</s>" : "</span>");
                i = end + 2;
                continue;
            }
        }
        if ((c === "*" || c === "_") && s[i + 1] !== c && !blankAt(s[i + 1]) && !(c === "_" && wordAt(s[i - 1]))) {
            const end = closer(s, i + 1, c);
            if (end >= 0 && end < to) {
                out.html.push("<i>");
                inline(s, i + 1, end, ink, out);
                out.html.push("</i>");
                i = end + 1;
                continue;
            }
        }
        put(c, i);
        i++;
    }
}

/** @param {string} s @param {number} i @param {number} to */
function linkAt(s, i, to) {
    let depth = 0, k = i;
    for (; k < to; k++) {
        if (s[k] === "\\") { k++; continue; }
        if (s[k] === "[") depth++;
        else if (s[k] === "]" && --depth === 0) break;
    }
    if (k >= to || s[k + 1] !== "(") return null;
    let paren = 0, j = k + 2;
    for (; j < to; j++) {
        if (s[j] === "(") paren++;
        else if (s[j] === ")") { if (paren === 0) break; paren--; }
        else if (s[j] === " " && paren === 0) {
            const rest = s.slice(j, to);
            const t = /^ +(?:"[^"]*"|'[^']*')\s*\)/.exec(rest);
            if (!t) return null;
            return { textEnd: k, url: s.slice(k + 2, j).replace(/^<|>$/g, ""), end: j + t[0].length };
        }
    }
    if (j >= to) return null;
    return { textEnd: k, url: s.slice(k + 2, j).replace(/^<|>$/g, ""), end: j + 1 };
}

/**
 * Markdown inline text as Qt rich text, with the source offset of every shown character.
 * @param {unknown} text @param {Ink} [ink]
 * @returns {{ html: string, map: number[] }}
 */
export function render(text, ink) {
    const s = String(text || "");
    /** @type {{ html: string[], map: number[] }} */
    const out = { html: [], map: [] };
    if (s.length > PLAIN_LIMIT) {
        for (let i = 0; i < s.length; i++) { out.html.push(escape(s[i])); out.map.push(i); }
    } else {
        inline(s, 0, s.length, ink || {}, out);
    }
    out.map.push(s.length);
    return { html: "<span style=\"white-space:pre-wrap\">" + out.html.join("") + "</span>", map: out.map };
}

/** @param {string} raw */
export function renderCode(raw) {
    const i = classify(raw);
    const parts = [];
    const map = [];
    for (let k = 0; k < i.body.length; k++) {
        const c = i.body[k];
        if (c === "\r") continue;
        parts.push(c === "\n" ? "<br>" : escape(c));
        map.push(i.start + k);
    }
    map.push(i.start + i.body.length);
    const html = parts.join("");
    return { html: "<span style=\"white-space:pre-wrap\">" + html + "</span>", map };
}

/** @param {string} line */
function cells(line) {
    let s = line.trim();
    if (s.startsWith("|")) s = s.slice(1);
    if (s.endsWith("|") && !s.endsWith("\\|")) s = s.slice(0, -1);
    const out = [];
    let cur = "";
    for (let i = 0; i < s.length; i++) {
        if (s[i] === "\\" && s[i + 1] === "|") { cur += "|"; i++; continue; }
        if (s[i] === "|") { out.push(cur.trim()); cur = ""; continue; }
        cur += s[i];
    }
    out.push(cur.trim());
    return out;
}

/** @param {string} raw @param {Ink} [ink] @param {{ edge?: string, pad?: number }} [grid] */
export function renderTable(raw, ink, grid) {
    const lines = String(raw || "").split("\n").map(l => l.replace(/\r$/, ""));
    const rule = lines.length > 1 && TABLE_RULE.test(lines[1]) ? cells(lines[1]) : [];
    const align = rule.map(c => c.startsWith(":") && c.endsWith(":") ? "center" : c.endsWith(":") ? "right" : "left");
    const rows = lines.filter((_, i) => !(i === 1 && rule.length));
    const pad = grid && grid.pad ? grid.pad : 6;
    const parts = ["<table cellspacing=\"0\" cellpadding=\"" + pad + "\"" + (grid && grid.edge ? " border=\"1\" style=\"border-color:" + grid.edge + "; border-style:solid\"" : "") + ">"];
    rows.forEach((line, r) => {
        parts.push("<tr>");
        cells(line).forEach((c, k) => {
            const tag = r === 0 && rule.length ? "th" : "td";
            const html = render(c, ink).html;
            parts.push("<" + tag + " align=\"" + (align[k] || "left") + "\">" + (tag === "th" ? "<span style=\"" + (ink && ink.bold ? "font-family:'" + attr(ink.bold) + "'; " : "") + "font-weight:700\">" + html + "</span>" : html) + "</" + tag + ">");
        });
        parts.push("</tr>");
    });
    parts.push("</table>");
    return { html: parts.join(""), map: [0] };
}

/** @param {string} raw @param {number} at */
function nextNumber(raw, at) {
    void at;
    const m = NUMBERED.exec(raw) || /^([ \t]*)(\d{1,9})([.)])/.exec(raw);
    if (!m) return "1.";
    return String(Number(m[2]) + 1) + m[3];
}

/** @param {Info} i @param {string} raw */
function prefixFor(i, raw) {
    if (i.kind === "task") return i.indent + (/^\d/.test(i.marker) ? nextNumber(raw, 0) : i.marker) + " [ ] ";
    if (i.kind === "numbered") return i.indent + nextNumber(raw, 0) + " ";
    if (i.kind === "bullet") return i.indent + i.marker + " ";
    return "";
}

/**
 * What Enter does at `at` (an offset in raw): the rows that replace this one, and where the caret goes.
 * Returns null when the block takes the newline itself (code, tables).
 * @param {string} raw @param {number} at
 * @returns {{ rows: string[], row: number, caret: number } | null}
 */
export function split(raw, at) {
    const i = classify(raw);
    const pos = Math.max(0, Math.min(raw.length, at));
    if (i.kind === "code") {
        if (raw.indexOf("\n") < 0) {
            const f = fenceOf(raw);
            const fence = f ? f.char.repeat(f.size) : "```";
            return { rows: [raw + "\n\n" + fence], row: 0, caret: raw.length + 1 };
        }
        return null;
    }
    if (i.kind === "table") return null;
    if (isList(i.kind)) {
        if (raw.slice(i.lead).trim() === "") {
            if (i.indent) {
                const out = outdent(raw);
                return { rows: [out], row: 0, caret: classify(out).lead };
            }
            return { rows: [""], row: 0, caret: 0 };
        }
        const head = raw.slice(0, Math.max(pos, i.lead));
        const prefix = prefixFor(i, raw);
        return { rows: [head, prefix + raw.slice(Math.max(pos, i.lead))], row: 1, caret: prefix.length };
    }
    if (i.kind === "quote") {
        if (i.body.trim() === "") return { rows: [""], row: 0, caret: 0 };
        if (pos >= i.start) {
            const prefix = raw.slice(0, i.start);
            return { rows: [raw.slice(0, pos), prefix + raw.slice(pos)], row: 1, caret: prefix.length };
        }
    }
    if (i.kind === "heading" && pos === 0 && raw !== "") return { rows: ["", raw], row: 1, caret: 0 };
    return { rows: [raw.slice(0, pos), raw.slice(pos)], row: 1, caret: 0 };
}

/** @param {string} raw */
function unit(raw) {
    const i = classify(raw);
    if (/\t/.test(i.indent)) return "\t";
    if (i.kind === "numbered" || (i.kind === "task" && /^\d/.test(i.marker))) return " ".repeat(i.marker.length + 1);
    return "  ";
}

/** @param {string} raw */
export function indent(raw) {
    const i = classify(raw);
    if (!isList(i.kind) || i.depth >= 6) return raw;
    return unit(raw) + raw;
}

/** @param {string} raw */
export function outdent(raw) {
    const i = classify(raw);
    if (!isList(i.kind) || !i.indent) return raw;
    if (i.indent.startsWith("\t")) return raw.slice(1);
    const n = Math.min(unit(raw).length, (/^ */.exec(raw) || [""])[0].length);
    return raw.slice(Math.max(1, n));
}

/** @param {string} raw */
export function toggle(raw) {
    const m = TASK.exec(raw);
    if (!m) return raw;
    const box = raw.indexOf("[", m[1].length + m[2].length);
    return raw.slice(0, box + 1) + (m[3] === " " ? "x" : " ") + raw.slice(box + 2);
}

/**
 * Ctrl+L: a list item or line becomes a checklist item, and a checklist item a line again.
 * @param {string} raw
 */
export function checklist(raw) {
    const i = classify(raw);
    if (i.kind === "task") return i.indent + raw.slice(i.lead);
    if (i.kind === "bullet" || i.kind === "numbered") return i.indent + "- [ ] " + raw.slice(i.lead);
    const lead = (/^[ \t]*/.exec(raw) || [""])[0];
    return lead + "- [ ] " + contentOf(raw).replace(/^[ \t]*/, "");
}

/** @param {string} raw */
export function contentOf(raw) {
    const i = classify(raw);
    if (i.kind === "code" || i.kind === "table") return i.body;
    if (i.kind === "divider") return "";
    if (i.kind === "heading" || i.kind === "quote" || isList(i.kind)) return raw.slice(i.start);
    return raw;
}

/**
 * The "/" menu: this row as another kind. `rest` is text that moves to a new row after it (a divider keeps none).
 * @param {string} raw @param {string} kind @param {number} [at]
 * @returns {{ raw: string, caret: number, rest: string | null }}
 */
export function convert(raw, kind, at) {
    const i = classify(raw);
    const text = contentOf(raw);
    const flat = text.replace(/\n/g, " ");
    const from = i.kind === "code" ? i.start : raw.length - text.length;
    const off = at === undefined ? text.length : Math.max(0, Math.min(text.length, at - from));
    const keep = isList(i.kind) ? i.indent : "";
    /** @type {Record<string, string>} */
    const heads = { h1: "# ", h2: "## ", h3: "### ", quote: "> ", bullet: keep + "- ", numbered: keep + "1. ", task: keep + "- [ ] " };
    if (kind === "code") return { raw: "```\n" + text + "\n```", caret: 4 + off, rest: null };
    if (kind === "divider") return { raw: "---", caret: 3, rest: flat.trim() === "" ? "" : flat };
    const head = kind === "paragraph" ? "" : heads[kind] || "";
    return { raw: head + flat, caret: head.length + off, rest: null };
}

/**
 * Typing shortcuts beyond what reading the line already gives ("# ", "- ", "1. ", "> ", "---"):
 * "[] " or "[ ] " at the start of a line or list item becomes a checklist item.
 * @param {string} raw @param {number} caret
 * @returns {{ raw: string, caret: number } | null}
 */
export function shortcut(raw, caret) {
    const i = classify(raw);
    if (i.kind === "bullet" || i.kind === "numbered") {
        const m = BOX.exec(raw.slice(i.lead));
        if (m && !m[1] && caret === i.lead + m[0].length) {
            const out = i.indent + "- [ ] " + raw.slice(i.lead + m[0].length);
            return { raw: out, caret: i.indent.length + 6 };
        }
        return null;
    }
    if (i.kind !== "paragraph") return null;
    const m = BOX.exec(raw);
    if (m && caret === m[0].length) {
        const out = m[1] + "- [ ] " + raw.slice(m[0].length);
        return { raw: out, caret: m[1].length + 6 };
    }
    return null;
}

/**
 * The menu entries that match what follows "/".
 * @param {string} query
 */
export function menu(query) {
    const q = String(query || "").trim().toLowerCase();
    if (!q) return MENU.slice();
    return MENU.filter(e => e.label.toLowerCase().includes(q) || e.words.split(" ").some(w => w.startsWith(q)));
}

/**
 * Where a "/" menu is being typed: the slash's offset and the words after it, or null.
 * @param {string} text @param {number} caret
 */
export function slashAt(text, caret) {
    const s = String(text || "");
    const at = s.lastIndexOf("/", caret - 1);
    if (at < 0) return null;
    if (at > 0 && !/\s/.test(s[at - 1])) return null;
    const query = s.slice(at + 1, caret);
    if (!QUERY.test(query)) return null;
    return { at, query };
}

/**
 * The same edit applied to the stored text, so characters the editor shows differently
 * (a no-break space) stay as they were outside what changed.
 * @param {string} stored @param {string} before @param {string} after
 */
export function patch(stored, before, after) {
    if (stored.length !== before.length) return after;
    let p = 0;
    const max = Math.min(before.length, after.length);
    while (p < max && before[p] === after[p]) p++;
    let q = 0;
    while (q < max - p && before[before.length - 1 - q] === after[after.length - 1 - q]) q++;
    return stored.slice(0, p) + after.slice(p, after.length - q) + stored.slice(stored.length - q);
}

/**
 * The smallest splice that turns `a` into `b`.
 * @param {string[]} a @param {string[]} b
 */
export function diff(a, b) {
    let p = 0;
    const max = Math.min(a.length, b.length);
    while (p < max && a[p] === b[p]) p++;
    let q = 0;
    while (q < max - p && a[a.length - 1 - q] === b[b.length - 1 - q]) q++;
    return { at: p, remove: a.length - p - q, insert: b.slice(p, b.length - q) };
}

/**
 * The source offset for a position in the shown text.
 * @param {number[]} map @param {number} pos
 */
export function sourceAt(map, pos) {
    if (!map || !map.length) return 0;
    return map[Math.max(0, Math.min(map.length - 1, pos | 0))];
}

/**
 * The shown position for a source offset (the first shown character at or after it).
 * @param {number[]} map @param {number} at
 */
export function shownAt(map, at) {
    if (!map || !map.length) return 0;
    for (let i = 0; i < map.length; i++) if (map[i] >= at) return i;
    return map.length - 1;
}

/**
 * 0 for no checkbox, 1 for an open one, 2 for a ticked one.
 * @param {string} raw
 */
export function task(raw) {
    if (raw.indexOf("[") < 0 || raw.indexOf("\n") >= 0) return 0;
    const m = TASK.exec(raw);
    return !m ? 0 : m[3] === " " ? 1 : 2;
}

/** @param {Row[]} rows */
export function count(rows) {
    let all = 0, done = 0;
    for (const r of rows) {
        const t = task(r.raw);
        if (t) { all++; if (t === 2) done++; }
    }
    return { all, done };
}

/**
 * An open fence left with blocks after it is closed, so the file reads back as the editor showed it.
 * @param {string} raw
 */
export function sealed(raw) {
    const i = classify(raw);
    if (i.kind !== "code" || i.closed) return raw;
    const nl = raw.indexOf("\n");
    const f = fenceOf((nl < 0 ? raw : raw.slice(0, nl)).replace(/\r$/, ""));
    const fence = f ? f.char.repeat(f.size) : "```";
    const cr = nl > 0 && raw[nl - 1] === "\r" ? "\r" : "";
    if (nl >= 0 && /\n\r?$/.test(raw) && raw.length > nl + 1) return raw + fence + cr;
    return raw + cr + "\n" + fence + cr;
}

/**
 * What one Tab is inside a code block: a tab if its lines use tabs, else the narrowest indent it has (4 spaces if none).
 * @param {string} raw
 */
export function tabUnit(raw) {
    const i = classify(raw);
    let least = 0;
    for (const line of i.body.split("\n")) {
        if (line.startsWith("\t")) return "\t";
        const n = (/^ */.exec(line) || [""])[0].length;
        if (n > 0 && n < line.length && (!least || n < least)) least = n;
    }
    return " ".repeat(least >= 2 && least <= 8 ? least : 4);
}

/**
 * Tab and Shift+Tab inside a code block. `a`..`b` is the selection in raw; with none, Tab indents at the caret.
 * A selection over lines, or Shift+Tab, indents or outdents each line it touches. The fences never move.
 * @param {string} raw @param {number} a @param {number} b @param {boolean} back
 * @returns {{ raw: string, a: number, b: number }}
 */
export function codeTab(raw, a, b, back) {
    const i = classify(raw);
    const lo = Math.max(i.start, Math.min(a, b)), hi = Math.max(i.start, Math.max(a, b));
    const unit = tabUnit(raw);
    if (i.kind !== "code" || i.start > raw.length) return { raw, a, b };
    const end = i.start + i.body.length;
    if (!back && lo === hi) {
        const at = Math.min(lo, end);
        return { raw: raw.slice(0, at) + unit + raw.slice(at), a: at + unit.length, b: at + unit.length };
    }
    const first = Math.max(i.start, raw.lastIndexOf("\n", Math.min(lo, end) - 1) + 1);
    const last = Math.min(hi > lo && raw[hi - 1] === "\n" ? hi - 1 : hi, end);
    /** @type {{ at: number, cut: number, add: number }[]} */
    const edits = [];
    for (let at = first; at <= last;) {
        const stop = raw.indexOf("\n", at);
        const lineEnd = stop < 0 || stop > end ? end : stop;
        const line = raw.slice(at, lineEnd);
        if (back) {
            const cut = line.startsWith("\t") ? 1 : Math.min(unit === "\t" ? 4 : unit.length, (/^ */.exec(line) || [""])[0].length);
            if (cut) edits.push({ at, cut, add: 0 });
        } else if (line.length) {
            edits.push({ at, cut: 0, add: unit.length });
        }
        if (lineEnd >= end) break;
        at = lineEnd + 1;
    }
    let out = "", from = 0;
    for (const e of edits) {
        out += raw.slice(from, e.at) + (e.add ? unit : "");
        from = e.at + e.cut;
    }
    out += raw.slice(from);
    const move = (/** @type {number} */ p) => {
        let q = p;
        for (const e of edits) {
            if (e.add && p >= e.at && !(p === e.at && p === lo && lo !== hi)) q += e.add;
            if (e.cut && p > e.at) q -= Math.min(e.cut, p - e.at);
        }
        return q;
    };
    const na = move(a), nb = move(b);
    return { raw: out, a: Math.max(0, Math.min(out.length, na)), b: Math.max(0, Math.min(out.length, nb)) };
}
