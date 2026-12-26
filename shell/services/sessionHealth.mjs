// @ts-check
import { bytes, fromKiB } from "./sizes.mjs";

export const SWAP_HALF = 0.5;
export const SWAP_HIGH = 0.75;
export const GLYPH_SWAP = "\u{f04c4}";
export const GLYPH_UNIT = "\u{f0026}";
export const GLYPH_BACKUP = "\u{f006a}";

const SAFE_SERVICE = /^[A-Za-z0-9@._:-]+\.service$/;
const TRANSIENT_ANON = /^run-p\d+-/;

/** @typedef {{ unit: string, stem: string, label: string }} FailedUnit */
/** @typedef {{ id: string, level: "warn", glyph: string, title: string, detail: string, action: string, panel: string, settingsPage?: string, runUnit?: string, unitLabel?: string, health: true, sig: string }} HealthAlert */

/** @param {unknown} name @returns {boolean} */
export function safeUnitName(name) {
    return typeof name === "string" && SAFE_SERVICE.test(name);
}

/** @param {string} unit @returns {string} */
export function stemOf(unit) {
    return unit.replace(/\.(service|path|timer|socket|scope)$/, "");
}

/** @param {string} unit @returns {string} */
export function humanName(unit) {
    const clean = stemOf(unit).replace(/@.*$/, "");
    const words = clean.split(/[-_.\s]+/).filter(Boolean);
    if (!words.length) return "Background service";
    return words.map(w => w.charAt(0).toUpperCase() + w.slice(1)).join(" ");
}

/**
 * @param {unknown} text
 * @returns {{ backups: FailedUnit[], services: FailedUnit[] }}
 */
export function parseFailedUnits(text) {
    /** @type {Map<string, FailedUnit>} */
    const backups = new Map();
    /** @type {Map<string, FailedUnit>} */
    const services = new Map();
    for (const raw of String(text || "").split("\n")) {
        const line = raw.replace(/^[●•×\s]+/, "").trim();
        if (!line) continue;
        const m = /^(\S+)\s+\S+\s+\S+\s+\S+(?:\s+(.*))?$/.exec(line);
        const unit = m ? m[1] : line.split(/\s+/)[0];
        const desc = m && m[2] ? m[2] : "";
        if (!unit || unit.endsWith(".scope") || TRANSIENT_ANON.test(unit)) continue;
        const stem = stemOf(unit);
        const bucket = /backup/i.test(unit) || /backup/i.test(desc) ? backups : services;
        const existing = bucket.get(stem);
        if (!existing || (!safeUnitName(existing.unit) && safeUnitName(unit))) {
            bucket.set(stem, { unit, stem, label: humanName(unit) });
        }
    }
    const sortByStem = (/** @type {FailedUnit} */ a, /** @type {FailedUnit} */ b) => a.stem.localeCompare(b.stem);
    return {
        backups: Array.from(backups.values()).sort(sortByStem),
        services: Array.from(services.values()).sort(sortByStem),
    };
}

/**
 * @param {{ failedText?: unknown, swapTotalKiB?: number, swapFreeKiB?: number } | null | undefined} input
 * @returns {HealthAlert[]}
 */
export function alerts(input) {
    if (!input || typeof input !== "object") return [];
    /** @type {HealthAlert[]} */
    const out = [];
    const { backups, services } = parseFailedUnits(input.failedText);
    if (backups.length) {
        const one = backups.length === 1;
        const first = backups[0];
        const canRun = one && safeUnitName(first.unit);
        out.push({
            id: "health:backup",
            level: "warn",
            glyph: GLYPH_BACKUP,
            title: one ? "A backup stopped" : backups.length + " backups stopped",
            detail: one ? first.label + " didn’t finish" : first.label + " and " + (backups.length - 1) + " more didn’t finish",
            action: canRun ? "Run again" : "Open check",
            panel: "settings",
            settingsPage: "about",
            runUnit: canRun ? first.unit : "",
            unitLabel: first.label,
            health: true,
            sig: backups.map(b => b.unit).join(","),
        });
    }
    if (services.length) {
        const one = services.length === 1;
        const first = services[0];
        out.push({
            id: "health:units",
            level: "warn",
            glyph: GLYPH_UNIT,
            title: one ? "A background service stopped" : services.length + " background services stopped",
            detail: one ? first.label + " stopped working" : first.label + " and " + (services.length - 1) + " more stopped working",
            action: "Open check",
            panel: "settings",
            settingsPage: "about",
            health: true,
            sig: services.map(s => s.unit).join(","),
        });
    }
    const total = Number(input.swapTotalKiB) || 0;
    const free = Number(input.swapFreeKiB) || 0;
    if (total > 0 && free >= 0 && free < total) {
        const used = total - free;
        const ratio = used / total;
        if (ratio > SWAP_HALF) {
            out.push({
                id: "health:swap",
                level: "warn",
                glyph: GLYPH_SWAP,
                title: "Swap is over half full",
                detail: bytes(fromKiB(used)) + " of " + bytes(fromKiB(total)) + " in use · close idle apps to free room",
                action: "Open System",
                panel: "system",
                health: true,
                sig: ratio >= SWAP_HIGH ? "high" : "half",
            });
        }
    }
    return out;
}

/**
 * @param {HealthAlert[]} items
 * @param {unknown} told
 * @returns {{ told: Record<string, string>, say: HealthAlert[] }}
 */
export function tell(items, told) {
    const prev = /** @type {Record<string, unknown>} */ (told && typeof told === "object" && !Array.isArray(told) ? told : {});
    /** @type {Record<string, string>} */
    const next = {};
    /** @type {HealthAlert[]} */
    const say = [];
    for (const item of items || []) {
        if (!item || !item.id || !item.sig) continue;
        next[item.id] = item.sig;
        if (prev[item.id] !== item.sig) say.push(item);
    }
    return { told: next, say };
}
