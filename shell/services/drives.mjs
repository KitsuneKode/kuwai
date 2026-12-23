// @ts-check

/** @typedef {{ path: string, type?: string, tran?: string | null, hotplug?: boolean, rm?: boolean, size?: number, label?: string | null, model?: string | null, vendor?: string | null, mountpoints?: (string | null)[], children?: Block[] }} Block */
/** @typedef {{ path: string, title: string, size: string, removable: boolean, mounted: boolean, part: string }} Drive */

export const LIST = ["lsblk", "-J", "-b", "-o", "NAME,PATH,TYPE,TRAN,HOTPLUG,RM,SIZE,LABEL,MODEL,VENDOR,MOUNTPOINTS"];

/** @param {string} text @returns {Block[] | null} */
export function parse(text) {
    try { return JSON.parse(text).blockdevices || []; } catch (e) { return null; }
}

/** @param {Block} block @returns {Block[]} */
function below(block) {
    /** @type {Block[]} */
    const out = [];
    for (const child of block.children || []) out.push(child, ...below(child));
    return out;
}

/** @param {Block[]} blocks @param {(n: number) => string} bytes @returns {Drive[]} */
export function usb(blocks, bytes) {
    return blocks.filter(d => d.type === "disk" && (d.tran === "usb" || d.tran === "mmc") && d.hotplug).map(d => {
        const parts = below(d);
        const all = parts.concat([d]);
        const label = (all.find(p => p.label) || { label: "" }).label || "";
        const name = [d.vendor, d.model].map(x => (x || "").trim()).filter(x => x).join(" ");
        return { path: d.path, title: label || name || "USB Drive", size: bytes(d.size || 0), removable: !!d.rm,
                 mounted: all.some(p => (p.mountpoints || []).some(m => m)), part: (parts[0] || d).path };
    });
}

/** @param {Drive[]} was @param {Drive[]} now @returns {{ added: Drive[], gone: Drive[] }} */
export function changes(was, now) {
    return { added: now.filter(x => !was.some(w => w.path === x.path)), gone: was.filter(w => !now.some(x => x.path === w.path)) };
}

/** @param {Drive} d */
function base(d) {
    return { key: "drive:" + d.path, glyph: d.removable ? "usb" : "hard-drive", image: "", title: d.title, battery: -1, gone: false, link: "usb" };
}

/** @param {Drive} d @param {unknown} tone @param {(d: Drive) => void} open @param {(d: Drive) => void} eject */
export function arrived(d, tone, open, eject) {
    return Object.assign(base(d), { state: "Connected", tone, detail: d.size, open: () => open(d), act: { icon: "eject", name: "Eject " + d.title, run: () => eject(d) } });
}

/** @param {Drive} d @param {unknown} tone */
export function left(d, tone) {
    return Object.assign(base(d), { state: "Disconnected", tone, detail: d.mounted ? "Removed without ejecting" : "", gone: true });
}

/** @param {Drive} d @param {unknown} tone */
export function writing(d, tone) {
    return Object.assign(base(d), { state: "Finishing", tone, detail: "Don’t unplug yet", quiet: true, open: () => {} });
}

/** @param {Drive} d @param {unknown} tone */
export function safe(d, tone) {
    return Object.assign(base(d), { state: "Safe to unplug", tone, detail: "", open: () => {} });
}

/** @param {Drive[]} list @param {(d: Drive) => void} eject @param {(d: Drive) => void} open */
export function actions(list, eject, open) {
    return [
        ...list.map(d => ({ name: "Eject " + d.title, sub: "Make it safe to unplug", also: "usb unmount remove safely drive stick disk", mark: "eject", run: () => eject(d) })),
        ...list.map(d => ({ name: "Open " + d.title, sub: d.size, also: "usb mount files drive stick disk", mark: d.removable ? "usb" : "hard-drive", run: () => open(d) }))
    ];
}

/** @param {Record<string, boolean>} marks @param {string[]} paths @returns {Record<string, boolean>} */
export function without(marks, paths) {
    /** @type {Record<string, boolean>} */
    const out = {};
    for (const k of Object.keys(marks)) if (!paths.includes(k)) out[k] = true;
    return out;
}

/** @param {string} text @returns {{ ok: boolean, why?: string, apps?: string[], at?: string }} */
export function answer(text) {
    try { return Object.assign({ ok: false }, JSON.parse(text)); } catch (e) { return { ok: false, why: "" }; }
}

/** @param {{ why?: string, apps?: string[] }} said @returns {string} */
export function why(said) {
    const apps = said.apps || [];
    switch (said.why) {
    case "busy": return apps.length === 1 ? apps[0] + " is still using it" : apps.length ? apps.slice(0, 3).join(", ") + " are still using it" : "An app is still using it";
    case "missing": return "It was already unplugged";
    case "system": return "Your system runs from it";
    case "locked": return "It is encrypted. Unlock it in Files first";
    case "empty": return "It has no files that can be opened";
    default: return "It is still connected";
    }
}
