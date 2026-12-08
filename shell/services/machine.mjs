// @ts-check
import { safeLink } from "./links.mjs";

/**
 * @typedef {{ name: string, at: number, size: string, why: string }} Snapshot
 * @typedef {{ form: string, cpu: string, graphics: string, gsp: string, displays: string, ddc: boolean }} Hardware
 * @typedef {{ name: string, url: string, host: string, id: string, slug: string, icon: string }} WebApp
 * @typedef {"ok" | "warn" | "bad"} DoctorLevel
 * @typedef {{ level: DoctorLevel, text: string, fix: string, more: string[] }} DoctorItem
 * @typedef {{ passed: number, warnings: number, issues: number, items: DoctorItem[], summary: string }} DoctorReport
 */

const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
const SNAPSHOT = /^(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})(?:-\d+)?$/;

/** @type {Record<string, string>} */
const VENDORS = { nvidia: "NVIDIA", amd: "AMD", intel: "Intel", other: "Other" };

/** @param {string} name @returns {number} */
export function snapshotTime(name) {
    const m = SNAPSHOT.exec(String(name || ""));
    if (!m) return 0;
    const [y, mo, d, h, mi, s] = m.slice(1, 7).map(Number);
    return new Date(y, mo - 1, d, h, mi, s).getTime();
}

/** @param {string} text @returns {Snapshot[]} */
export function snapshots(text) {
    /** @type {Snapshot[]} */
    const out = [];
    for (const line of String(text || "").split("\n")) {
        const m = /^(\d{8}-\d{6}(?:-\d+)?)\s+(\S+)\s*(.*)$/.exec(line.trim());
        if (!m) continue;
        out.push({ name: m[1], at: snapshotTime(m[1]), size: m[2], why: m[3].trim() });
    }
    return out;
}

/** @param {number} at @param {number} now @returns {string} */
export function whenText(at, now) {
    if (!at) return "";
    const t = new Date(at), n = new Date(now);
    const hm = String(t.getHours()).padStart(2, "0") + ":" + String(t.getMinutes()).padStart(2, "0");
    const day = (/** @type {Date} */ x) => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime();
    const diff = Math.round((day(n) - day(t)) / 86400000);
    if (diff === 0) return "Today, " + hm;
    if (diff === 1) return "Yesterday, " + hm;
    const date = MONTHS[t.getMonth()] + " " + t.getDate();
    return (t.getFullYear() === n.getFullYear() ? date : date + ", " + t.getFullYear()) + ", " + hm;
}

/** @param {string} why @returns {string} */
export function whyText(why) {
    const w = String(why || "").trim();
    if (!w) return "";
    return w.charAt(0).toUpperCase() + w.slice(1);
}

/** @param {any} info @returns {Hardware | null} */
export function hardware(info) {
    if (!info || typeof info !== "object") return null;
    const vm = typeof info.vm === "string" && info.vm !== "no" && info.vm !== "" ? info.vm : "";
    const form = vm ? "Virtual machine (" + vm + ")" : info.laptop ? "Laptop" : "Desktop";
    const cpu = VENDORS[String(info.cpu || "other")] || "Other";
    const gpus = Array.isArray(info.gpus) ? info.gpus : [];
    /** @type {string[]} */
    const names = [];
    for (const g of gpus) {
        const label = VENDORS[String(g && g.vendor || "other")] || "Other";
        if (!names.includes(label)) names.push(label);
    }
    const nv = gpus.filter((/** @type {any} */ g) => g && g.vendor === "nvidia");
    const gsp = !nv.length ? "" : nv.every((/** @type {any} */ g) => g.gsp) ? "Open kernel modules (GSP)" : "Needs the older driver";
    const ext = Array.isArray(info.external_displays) ? info.external_displays.filter((/** @type {any} */ x) => typeof x === "string") : [];
    return {
        form,
        cpu,
        graphics: names.length ? names.join(" + ") : "None found",
        gsp,
        displays: ext.length ? ext.join(", ") : "None connected",
        ddc: ext.length > 0,
    };
}

const ANSI = /\x1b\[[0-?]*[ -\/]*[@-~]|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)?|\x1b[@-Z\\-_]/g;
const CONTROL = /[\x00-\x08\x0b-\x1f\x7f]/g;
const PATH = /(?:~|\/)(?:[\w.@+-]+\/)+([\w.@+-]+)/g;

/** @type {Record<string, DoctorLevel>} */
const MARKS = { "✓": "ok", "✗": "bad", "•": "warn", "!": "warn" };

/** @param {unknown} text @returns {string} */
export function stripAnsi(text) {
    return String(text ?? "").replace(ANSI, "").replace(/\r/g, "").replace(CONTROL, "");
}

/** @param {string} text @returns {string} */
function tidy(text) {
    return text.replace(PATH, "$1").replace(/\s+/g, " ").trim();
}

/** @param {number} n @param {string} one @param {string} many @returns {string} */
function count(n, one, many) { return n + " " + (n === 1 ? one : many); }

/** @param {unknown} text @returns {DoctorReport} */
export function doctorReport(text) {
    /** @type {DoctorItem[]} */
    const items = [];
    /** @type {DoctorItem | null} */
    let last = null;
    const seen = new Set();
    for (const raw of stripAnsi(text).split("\n")) {
        const line = raw.trim();
        if (!line) continue;
        const mark = /^([✓✗•!])\s+(.+)$/.exec(line);
        if (mark) {
            const level = MARKS[mark[1]];
            const body = tidy(mark[2]);
            const key = level + " " + body;
            if (seen.has(key)) { last = null; continue; }
            seen.add(key);
            last = { level, text: body, fix: "", more: [] };
            items.push(last);
            continue;
        }
        const fix = /^→\s*(.+)$/.exec(line);
        if (fix) {
            if (last) last.fix = last.fix ? last.fix + " · " + tidy(fix[1]) : tidy(fix[1]);
            continue;
        }
        if (last && last.level !== "ok" && /^\s{4,}/.test(raw) && last.more.length < 4) last.more.push(tidy(line));
    }
    const passed = items.filter(i => i.level === "ok").length;
    const warnings = items.filter(i => i.level === "warn").length;
    const issues = items.filter(i => i.level === "bad").length;
    const summary = !items.length ? "" : [count(passed, "passed", "passed"), count(issues, "issue", "issues")]
        .concat(warnings ? [count(warnings, "note", "notes")] : []).join(" · ");
    return { passed, warnings, issues, items, summary };
}

/** @param {unknown} url @returns {string} */
export function hostOf(url) {
    const m = /^https?:\/\/(?:[^@\/?#]*@)?([^\/?#:]+)/i.exec(String(url ?? "").trim());
    return m ? m[1].toLowerCase().replace(/^www\./, "") : "";
}

/** @param {unknown} text @returns {string} */
export function webAppName(text) {
    const name = String(text ?? "").replace(/\s+/g, " ").trim();
    const slug = name.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "");
    return slug && slug.length <= 64 ? name : "";
}

/** @param {unknown} text @returns {string} */
export function webAppUrl(text) {
    let url = String(text ?? "").trim();
    if (!url) return "";
    if (!/^[a-z][a-z0-9+.-]*:(?!\d)/i.test(url)) url = "https://" + url;
    if (/[\s"'`$\\]/.test(url)) return "";
    if (!safeLink(url) || !/^https?:\/\/[^\/?#]+/i.test(url) || !hostOf(url)) return "";
    return url;
}

/** @param {unknown} list @returns {WebApp[]} */
export function webApps(list) {
    if (!Array.isArray(list)) return [];
    /** @type {WebApp[]} */
    const out = [];
    for (const x of list) {
        if (!x || typeof x !== "object") continue;
        const slug = typeof x.slug === "string" ? x.slug : "";
        const id = typeof x.desktop_id === "string" ? x.desktop_id : slug ? "kuwai-webapp-" + slug : "";
        if (!slug || !id) continue;
        const url = typeof x.url === "string" && safeLink(x.url) && /^https?:/i.test(x.url) ? x.url : "";
        const name = typeof x.name === "string" && x.name.trim() ? x.name.trim() : slug;
        out.push({ name, url, host: hostOf(url), id, slug, icon: typeof x.icon === "string" ? x.icon : "" });
    }
    return out.sort((a, b) => a.name.toLowerCase().localeCompare(b.name.toLowerCase()));
}
