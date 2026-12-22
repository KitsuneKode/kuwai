// @ts-check

/** @typedef {{ id: string, label: string, glyph: string }} Section */

/** @type {Readonly<Record<string, readonly Section[]>>} */
export const GROUPS = Object.freeze({
    attention: [
        { id: "notifications", label: "Notifications", glyph: "\u{f009a}" },
        { id: "agents", label: "Agents", glyph: "\u{f0e7b}" },
        { id: "usage", label: "Usage", glyph: "\u{f029a}" }
    ],
    machine: [
        { id: "system", label: "System", glyph: "\u{f0ee0}" },
        { id: "cleanup", label: "Cleanup", glyph: "\u{f00e2}" }
    ]
});

/** @param {string} name @param {boolean} hostsCenter @returns {readonly Section[]} */
export function sectionsOf(name, hostsCenter) {
    for (const list of Object.values(GROUPS)) {
        const here = hostsCenter ? list : list.filter(s => s.id !== "notifications");
        if (here.some(s => s.id === name)) return here;
    }
    return [];
}

/** @param {string} a @param {string} b @param {boolean} hostsCenter @returns {boolean} */
export function beside(a, b, hostsCenter) {
    return a !== b && sectionsOf(a, hostsCenter).some(s => s.id === b);
}

/** @param {readonly Section[]} list @param {string} current @param {number} by @returns {string} */
export function step(list, current, by) {
    const at = list.findIndex(s => s.id === current);
    return at < 0 ? "" : list[(at + by + list.length) % list.length].id;
}

/**
 * @param {{ history: string[], panel: string, name: string, sameScreen: boolean, from?: string, hostsCenter: boolean }} p
 * @returns {string[]}
 */
export function historyAfter(p) {
    if (p.panel && p.sameScreen) {
        if (beside(p.panel, p.name, p.hostsCenter)) return p.history;
        if (p.panel !== p.name) return [...p.history, p.panel];
    }
    return p.from === "island" ? ["island"] : [];
}

