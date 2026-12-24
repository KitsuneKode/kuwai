// @ts-check

/** @typedef {{ id: string, tone: string, title: string, detail: string }} Note */
/** @typedef {{ name: string, from: string, to: string }} Pkg */
/** @typedef {{ possible: boolean, token: string, at: number, count: number, packages: Pkg[], missing: string[], notes: Note[] }} Review */

const UNREAD = "The list of packages couldn't be read. Open Software Update again in a minute.";

/** @param {number} n @returns {string} */
export function packages(n) {
    return n + (n === 1 ? " package" : " packages");
}

/** @param {number} at @param {number} now @returns {string} */
export function when(at, now) {
    const d = new Date(at), today = new Date(now), before = new Date(now);
    before.setDate(before.getDate() - 1);
    if (d.toDateString() === today.toDateString()) return "Today";
    if (d.toDateString() === before.toDateString()) return "Yesterday";
    const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
    return d.getDate() + " " + months[d.getMonth()] + (d.getFullYear() === today.getFullYear() ? "" : " " + d.getFullYear());
}

/** @param {string} text @returns {{ review: Review | null, trouble: string }} */
export function read(text) {
    /** @type {any} */
    let r = null;
    try { r = JSON.parse(text); } catch (e) { return { review: null, trouble: UNREAD }; }
    if (!r || typeof r !== "object") return { review: null, trouble: UNREAD };
    if (r.possible !== true) return { review: null, trouble: typeof r.why === "string" && r.why ? r.why : UNREAD };
    if (!/^\d{1,4}:[0-9a-f]{64}$/.test(String(r.token || "")) || !Array.isArray(r.packages) || !r.packages.length) return { review: null, trouble: UNREAD };
    return { review: Object.assign({}, r, { missing: Array.isArray(r.missing) ? r.missing : [], notes: Array.isArray(r.notes) ? r.notes : [] }), trouble: "" };
}

/** @param {string} bin @param {Review} review @returns {string[]} */
export function startArgs(bin, review) {
    return [bin, "start", "--undo=" + review.token].concat(review.missing.length ? ["--fetch=" + review.missing.length] : []);
}

/** @param {Review | null} review @returns {string} */
export function button(review) {
    if (!review) return "Undo update";
    return review.missing.length ? "Download " + review.missing.length + " and undo" : "Undo update";
}

/** @param {boolean} ok @param {boolean} partial @returns {string} */
export function ended(ok, partial) {
    return ok ? "Update undone" : partial ? "Partly undone" : "Undo stopped";
}

/** @param {string} id @returns {string} */
export function mark(id) {
    /** @type {Record<string, string>} */
    const marks = { kernel: "warning", restart: "arrow-counter-clockwise", missing: "download-simple", aur: "package", added: "package", snapshot: "camera", data: "info" };
    return marks[id] || "info";
}
