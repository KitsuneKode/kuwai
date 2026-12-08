// @ts-check

/**
 * @typedef {{ name: string, at: number, size: string, why: string }} Snapshot
 * @typedef {{ form: string, cpu: string, graphics: string, gsp: string, displays: string, ddc: boolean }} Hardware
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
