// @ts-check

/**
 * @typedef {{ id: string, label: string, back: (() => (boolean | void)) | null, strip: boolean }} Layer
 */

/**
 * @param {Layer[]} layers @param {string} id @param {string} label
 * @param {(() => (boolean | void)) | null} back @param {boolean} [strip]
 * @returns {Layer[]}
 */
export function push(layers, id, label, back, strip) {
    const rest = (layers || []).filter(l => l.id !== id);
    if (!id) return rest;
    return [...rest, { id, label: String(label || ""), back: typeof back === "function" ? back : null, strip: strip !== false }];
}

/** @param {Layer[]} layers @param {string} id @returns {Layer[]} */
export function pop(layers, id) {
    const all = layers || [];
    return all.some(l => l.id === id) ? all.filter(l => l.id !== id) : all;
}

/** @param {Layer[]} layers @returns {Layer | null} */
export function top(layers) {
    const all = layers || [];
    return all.length ? all[all.length - 1] : null;
}

/** @param {Layer[]} layers @returns {string} */
export function stripLabel(layers) {
    const all = layers || [];
    for (let i = all.length - 1; i >= 0; i--) if (all[i].strip) return all[i].label;
    return "";
}

/** @param {Layer[]} layers @returns {boolean} */
export function shown(layers) {
    return (layers || []).some(l => l.strip);
}
