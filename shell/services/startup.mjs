// @ts-check
import { bytes } from "./sizes.mjs";

/** @typedef {{ id: string, name: string, about: string, on: boolean, running: boolean, once: boolean, bytes: number }} Item */

/** @param {string} text @returns {Item[] | null} */
export function read(text) {
    let found;
    try { found = JSON.parse(text); } catch (e) { return null; }
    if (!Array.isArray(found)) return null;
    return found.filter(r => r && typeof r.id === "string" && /^[A-Za-z0-9][A-Za-z0-9:_.\\-]*\.service$/.test(r.id) && typeof r.name === "string" && r.name)
        .map(r => ({ id: r.id, name: r.name, about: typeof r.about === "string" ? r.about : "", on: r.on === true,
            running: r.running === true, once: r.once === true, bytes: Math.max(0, Number(r.bytes) || 0) }));
}

/** @param {Item} item */
export function detail(item) {
    const now = item.running && item.bytes > 0 ? "Uses " + bytes(item.bytes) + " now" : item.once ? "Runs once and ends" : "Not running now";
    if (item.on || !item.running) return now;
    return now + ". Stays until you log out";
}

/** @param {Item[]} items */
export function total(items) {
    if (!items.length) return "Nothing you added starts by itself.";
    const held = items.filter(i => i.running).reduce((n, i) => n + i.bytes, 0);
    return held > 0 ? "Together they use " + bytes(held) + ". A change counts from your next login." : "A change counts from your next login.";
}

/** @param {Item[]} items @param {string} id @param {boolean} on @returns {Item[]} */
export function switched(items, id, on) {
    return items.map(i => i.id === id ? Object.assign({}, i, { on: on }) : i);
}
