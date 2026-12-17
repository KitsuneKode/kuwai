// @ts-check

/** @type {Record<string, string>} */
export const ENTITIES = { amp: "&", lt: "<", gt: ">", quot: "\"", apos: "'", nbsp: " ", ndash: "–", mdash: "—", hellip: "…", rsquo: "’", lsquo: "‘", rdquo: "”", ldquo: "“", copy: "©", reg: "®", trade: "™", middot: "·", bull: "•" };

/**
 * @param {string} t
 * @returns {string}
 */
export function decodeEntities(t) {
    return t.replace(/&(#x[0-9a-f]{1,6}|#\d{1,7}|[a-z]{2,8});/gi, (m, e) => {
        if (e[0] === "#") {
            const n = e[1] === "x" || e[1] === "X" ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10);
            return n > 0 && n <= 0x10ffff && !(n >= 0xd800 && n <= 0xdfff) ? String.fromCodePoint(n) : m;
        }
        const v = ENTITIES[e.toLowerCase()];
        return v === undefined ? m : v;
    });
}

/**
 * @param {unknown} t
 * @returns {string}
 */
export function readable(t) {
    return decodeEntities(String(t || "")
        .replace(/\r\n?/g, "\n")
        .replace(/[\u200b-\u200d\ufeff]/g, "")
        .replace(/<!--[\s\S]*?-->/g, "")
        .replace(/<(br|\/p|\/div|\/li|\/tr|\/h\d)\b[^>]*>/gi, "\n")
        .replace(/<[^>]+>/g, ""))
        .replace(/^[ \t]*(```|~~~).*$/gm, "")
        .replace(/^[ \t]*\|?[ \t]*:?-{3,}:?[ \t]*(\|[ \t]*:?-{3,}:?[ \t]*)*\|?[ \t]*$/gm, "")
        .replace(/^[ \t]*\|(.*)\|[ \t]*$/gm, (m, row) => row.split("|").map((/** @type {string} */ c) => c.trim()).filter((/** @type {string} */ c) => c).join("  ·  "))
        .replace(/!\[[^\]]*\]\([^)]*\)/g, "")
        .replace(/\[([^\]]+)\]\((?:[^()]|\([^)]*\))*\)/g, "$1")
        .replace(/https?:\/\/(?:www\.)?([^\/\s?#]+)[^\s)]*/g, "$1…")
        .replace(/^\s{0,3}#{1,6}\s+/gm, "")
        .replace(/^([ \t]*)[-*+]\s+(?:\[[ xX]\]\s+)?/gm, (m, ind) => "  ".repeat(Math.min(3, Math.floor(ind.replace(/\t/g, "  ").length / 2))) + "• ")
        .replace(/(\*\*|__)(.+?)\1/g, "$2").replace(/`([^`]+)`/g, "$1")
        .replace(/\*\*/g, "")
        .replace(/^\s*>\s?/gm, "")
        .replace(/[ \t]+\n/g, "\n").replace(/\n{3,}/g, "\n\n").trim();
}
