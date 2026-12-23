// Links that come from outside the shell (an Arch news item, an AUR page, a
// model's answer, a feed) open only when they are the web or mail: never
// file://, an app's own scheme (vscode://, t3code://) or javascript:. Every
// surface that opens such a link asks here first; nothing hands one to
// xdg-open unchecked (tests/security/test_links.py).
//
//   import "../../services/links.mjs" as Links
//   if (Links.safeLink(url)) Qt.openUrlExternally(url)
/** @param {unknown} url */
export function safeLink(url) {
    if (typeof url !== "string" || /[\x00-\x1f\x7f-\x9f\\\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069]/.test(url)) return false;
    const link = url.trim();
    return !/\s/.test(link) && /^(?:https?:\/\/[^/?#]+|mailto:.+)/i.test(link);
}

// The link if it may be opened, else "" (for a button's `enabled`).
/** @param {unknown} url */
export function webLink(url) { return safeLink(url) ? String(url).trim() : ""; }

/** @param {unknown} path @returns {string} */
export function savedFile(path) {
    const p = String(path || "");
    if (!/^\/[^\0\n\r]*\.(png|jpe?g|webp|avif|gif)$/i.test(p)) return "";
    return p.split("/").some(part => part === "." || part === "..") ? "" : p;
}
