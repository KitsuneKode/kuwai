// @ts-check
import { plain } from "./firmware.mjs";

/** @typedef {{ id: string, tone: string, icon: string, line: string }} Blocker */
/** @typedef {{ id: string, tone: string, icon: string, title: string, detail: string, action: string, link: string }} Note */
/** @typedef {{ lowSpace?: boolean, lowPower?: boolean, kernel?: boolean, handedOff?: boolean, systemName?: string, news?: unknown }} PreflightInput */

export const TITLE_MAX = 120;

/** @param {PreflightInput | null | undefined} s @returns {Blocker[]} */
export function blockers(s) {
    const st = s || {};
    /** @type {Blocker[]} */
    const out = [];
    if (st.lowSpace) out.push({ id: "space", tone: "red", icon: "hard-drives", line: "Less than 3 GB free on the system drive. Free some space first." });
    if (st.lowPower) out.push({ id: "power", tone: "orange", icon: "battery-warning", line: "The battery is below 30%. Plug in first." });
    return out;
}

/** @param {Blocker[]} list @returns {string} */
export function blockedLine(list) {
    if (!list || !list.length) return "";
    if (list.length === 1) return list[0].line;
    return "Plug in and free some space first: less than 3 GB free, battery below 30%.";
}

/** @param {PreflightInput | null | undefined} s @returns {Note[]} */
export function notes(s) {
    const st = s || {};
    /** @type {Note[]} */
    const out = [];
    const news = Array.isArray(st.news) ? st.news : [];
    for (const n of news) {
        if (!n || typeof n !== "object") continue;
        const title = plain(n.title, TITLE_MAX);
        if (!title) continue;
        out.push({
            id: "news:" + out.length, tone: "orange", icon: "warning", title,
            detail: "Arch news asks for a manual step with this update. Read it before updating.",
            action: typeof n.link === "string" && n.link ? "Read" : "", link: typeof n.link === "string" ? n.link : ""
        });
    }
    if (st.handedOff) {
        const who = plain(st.systemName, 40) || "Your system";
        out.push({
            id: "handoff", tone: "accent", icon: "arrow-counter-clockwise", title: who + " updates Arch packages",
            detail: "Its own update runs them. Your AUR packages are reviewed and built here.", action: "Terminal", link: ""
        });
    }
    if (st.kernel) {
        out.push({
            id: "kernel", tone: "accent", icon: "arrow-counter-clockwise", title: "Includes a new kernel",
            detail: "Install now and restart when ready. Your work stays open until you restart.", action: "", link: ""
        });
    }
    return out;
}

/** @param {Note[]} list @returns {string} */
export function summary(list) {
    if (!list || !list.length) return "";
    return list.length === 1 ? list[0].title : list[0].title + " · " + (list.length - 1) + " more";
}

/** @param {Note[]} list @returns {string} */
export function tone(list) {
    return (list || []).some(n => n.tone === "orange") ? "orange" : "accent";
}
