// @ts-check

/**
 * @typedef {{ id: string, name: string, url: string }} SearchEngine
 * @typedef {{ bang: string, id: string, name: string, url: string }} BangEntry
 * @typedef {{ engine: string, label: string, bang: string, term: string, url: string, title: string }} WebSearchResult
 */

/** @type {Readonly<Record<string, SearchEngine>>} */
export const ENGINES = Object.freeze({
    google: Object.freeze({ id: "google", name: "Google", url: "https://www.google.com/search?q=" }),
    duckduckgo: Object.freeze({ id: "duckduckgo", name: "DuckDuckGo", url: "https://duckduckgo.com/?q=" }),
    kagi: Object.freeze({ id: "kagi", name: "Kagi", url: "https://kagi.com/search?q=" }),
    perplexity: Object.freeze({ id: "perplexity", name: "Perplexity", url: "https://www.perplexity.ai/search?q=" })
});

/** @type {Readonly<Record<string, BangEntry>>} */
export const BANGS = Object.freeze({
    "!g": Object.freeze({ bang: "!g", id: "google", name: "Google", url: "https://www.google.com/search?q=" }),
    "!ddg": Object.freeze({ bang: "!ddg", id: "duckduckgo", name: "DuckDuckGo", url: "https://duckduckgo.com/?q=" }),
    "!kagi": Object.freeze({ bang: "!kagi", id: "kagi", name: "Kagi", url: "https://kagi.com/search?q=" }),
    "!pplx": Object.freeze({ bang: "!pplx", id: "perplexity", name: "Perplexity", url: "https://www.perplexity.ai/search?q=" }),
    "!gh": Object.freeze({ bang: "!gh", id: "github", name: "GitHub", url: "https://github.com/search?q=" }),
    "!yt": Object.freeze({ bang: "!yt", id: "youtube", name: "YouTube", url: "https://www.youtube.com/results?search_query=" }),
    "!arch": Object.freeze({ bang: "!arch", id: "arch", name: "Arch Wiki", url: "https://wiki.archlinux.org/index.php?search=" }),
    "!aur": Object.freeze({ bang: "!aur", id: "aur", name: "AUR", url: "https://aur.archlinux.org/packages?K=" }),
    "!npm": Object.freeze({ bang: "!npm", id: "npm", name: "npm", url: "https://www.npmjs.com/search?q=" }),
    "!mdn": Object.freeze({ bang: "!mdn", id: "mdn", name: "MDN", url: "https://developer.mozilla.org/en-US/search?q=" })
});

/**
 * @param {string} query
 * @returns {boolean}
 */
export function isBangQuery(query) {
    const m = /^\s*(![a-z]+)(?:\s|$)/i.exec(String(query || ""));
    return !!m && Object.prototype.hasOwnProperty.call(BANGS, m[1].toLowerCase());
}

/**
 * @param {string} query
 * @returns {{ entry: BangEntry, term: string } | null}
 */
export function parseBang(query) {
    const raw = String(query || "").trim();
    if (!raw) return null;
    const head = /^(![a-z]+)(?:\s+([\s\S]*))?$/i.exec(raw);
    if (head) {
        const key = head[1].toLowerCase();
        if (Object.prototype.hasOwnProperty.call(BANGS, key)) {
            return { entry: BANGS[key], term: String(head[2] || "").trim() };
        }
    }
    const tail = /^([\s\S]+?)\s+(![a-z]+)$/i.exec(raw);
    if (tail) {
        const key = tail[2].toLowerCase();
        if (Object.prototype.hasOwnProperty.call(BANGS, key)) {
            return { entry: BANGS[key], term: String(tail[1] || "").trim() };
        }
    }
    return null;
}

/**
 * @param {string} query
 * @param {string} [defaultEngine]
 * @returns {WebSearchResult | null}
 */
export function webSearchFor(query, defaultEngine) {
    const raw = String(query || "").trim();
    if (!raw) return null;
    const parsed = parseBang(raw);
    if (parsed) {
        const term = parsed.term;
        return {
            engine: parsed.entry.id,
            label: parsed.entry.name,
            bang: parsed.entry.bang,
            term: term,
            url: parsed.entry.url + encodeURIComponent(term),
            title: term ? "Search " + parsed.entry.name + " for “" + term + "”" : "Search " + parsed.entry.name
        };
    }
    const key = String(defaultEngine || "google").toLowerCase();
    const eng = Object.prototype.hasOwnProperty.call(ENGINES, key) ? ENGINES[key] : ENGINES.google;
    return {
        engine: eng.id,
        label: eng.name,
        bang: "",
        term: raw,
        url: eng.url + encodeURIComponent(raw),
        title: "Search " + eng.name + " for “" + raw + "”"
    };
}
