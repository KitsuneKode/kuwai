// @ts-check

/** @typedef {{ id: string, label: string, key: string }} Fix */
/** @typedef {{ at: number, say: string }} Moment */
/** @typedef {{ kind: string, say: string, fix: Fix | null, moments: Moment[] }} Report */

const FIXES = ["show", "activity", "balanced", "cleanup", "updates", "agents", "graphics"];

/** @type {Record<string, { icon: string, tone: string }>} */
const MARKS = {
    memory: { icon: "memory", tone: "orange" },
    heat: { icon: "thermometer-hot", tone: "red" },
    "disk-full": { icon: "hard-drive", tone: "orange" },
    disk: { icon: "hard-drive", tone: "blue" },
    program: { icon: "cpu", tone: "orange" },
    agents: { icon: "robot", tone: "indigo" },
    builds: { icon: "hammer", tone: "amber" },
    several: { icon: "cpu", tone: "orange" },
    background: { icon: "arrows-clockwise", tone: "blue" },
    mode: { icon: "battery-low", tone: "amber" },
    screen: { icon: "monitor", tone: "blue" },
    calm: { icon: "check", tone: "green" }
};

/** @param {string} kind @returns {{ icon: string, tone: string }} */
export function mark(kind) {
    return MARKS[kind] || { icon: "gauge", tone: "graphite" };
}

/** @returns {string[]} */
export function icons() {
    return Object.keys(MARKS).map(k => MARKS[k].icon).concat("gauge");
}

/** @param {any} f @returns {Fix | null} */
function fixOf(f) {
    if (!f || typeof f !== "object" || !FIXES.includes(f.id) || typeof f.label !== "string" || !f.label) return null;
    return { id: f.id, label: f.label, key: typeof f.key === "string" ? f.key : "" };
}

/** @param {unknown} text @returns {Report | null} */
export function read(text) {
    /** @type {any} */
    let r = null;
    try { r = JSON.parse(String(text || "")); } catch (e) { return null; }
    if (!r || typeof r !== "object" || typeof r.kind !== "string" || typeof r.say !== "string" || !r.say) return null;
    const rows = Array.isArray(r.moments) ? r.moments : [];
    return {
        kind: r.kind,
        say: r.say,
        fix: fixOf(r.fix),
        moments: rows.filter((/** @type {any} */ m) => m && Number(m.at) > 0 && typeof m.say === "string" && m.say)
            .map((/** @type {any} */ m) => ({ at: Number(m.at) * 1000, say: m.say }))
    };
}
