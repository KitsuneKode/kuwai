// @ts-check

/**
 * @typedef {"ok" | "stale" | "failed" | "missing" | "keyring" | "insecure"} SyncState
 * @typedef {{ index: number, state: SyncState, label: string, name: string }} Account
 * @typedef {{ title: string, detail: string, icon: string, severe: boolean }} SyncNote
 */

const STATES = ["ok", "stale", "failed", "missing", "keyring", "insecure"];
const LINE = /^X-KUWAI-SYNC:(\d+):([a-z]+):(.*)$/;

/** @param {string} v @returns {string} */
function icsText(v) { return v.replace(/\\n/gi, " ").replace(/\\([,;\\])/g, "$1").trim(); }

/** @param {string} text @returns {Account[]} */
export function syncOf(text) {
    /** @type {Account[]} */
    const out = [];
    /** @type {Account | null} */
    let cur = null;
    for (const raw of String(text || "").replace(/\r\n/g, "\n").split("\n")) {
        const m = LINE.exec(raw);
        if (m) {
            const state = /** @type {SyncState} */ (STATES.indexOf(m[2]) >= 0 ? m[2] : "failed");
            cur = { index: Number(m[1]), state: state, label: m[3].trim().slice(0, 80), name: "" };
            out.push(cur);
        } else if (raw === "X-RICE-END-OF-FILE") {
            cur = null;
        } else if (cur && !cur.name && /^X-WR-CALNAME[:;]/i.test(raw)) {
            cur.name = icsText(raw.slice(raw.indexOf(":") + 1)).slice(0, 80);
        }
    }
    return out;
}

/** @param {ReadonlyArray<Account>} accounts @returns {Account[]} */
export function troubled(accounts) { return accounts.filter(a => a.state !== "ok"); }

/** @param {ReadonlyArray<Account>} accounts @returns {boolean} */
export function blind(accounts) { return accounts.length > 0 && accounts.every(a => a.state !== "ok" && a.state !== "stale"); }

/** @param {Account} a @returns {SyncNote} */
export function noteOf(a) {
    const title = a.name || a.label || "Calendar " + a.index;
    switch (a.state) {
    case "stale": return { title: title, detail: "Couldn't sync · showing events saved earlier", icon: "cloud-slash", severe: false };
    case "missing": return { title: title, detail: "The calendar file isn't there", icon: "file-x", severe: true };
    case "keyring": return { title: title, detail: "Its link isn't in the keyring", icon: "key", severe: true };
    case "insecure": return { title: title, detail: "Only https links are synced", icon: "link-break", severe: true };
    case "ok": return { title: title, detail: "", icon: "calendar-check", severe: false };
    default: return { title: title, detail: "Couldn't sync · no events saved yet", icon: "cloud-warning", severe: true };
    }
}
