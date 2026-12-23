// @ts-check

/** @typedef {{ path: string, type?: string, tran?: string | null, hotplug?: boolean, rm?: boolean, size?: number, label?: string | null, model?: string | null, vendor?: string | null, mountpoints?: (string | null)[], children?: Block[] }} Block */
/** @typedef {{ path: string, title: string, size: string, removable: boolean, mounted: boolean, part: string }} Drive */

export const LIST = ["lsblk", "-J", "-b", "-o", "NAME,PATH,TYPE,TRAN,HOTPLUG,RM,SIZE,LABEL,MODEL,VENDOR,MOUNTPOINTS"];

/** @param {string} text @returns {Block[] | null} */
export function parse(text) {
    try { return JSON.parse(text).blockdevices || []; } catch (e) { return null; }
}

/** @param {Block[]} blocks @param {(n: number) => string} bytes @returns {Drive[]} */
export function usb(blocks, bytes) {
    return blocks.filter(d => d.type === "disk" && d.tran === "usb" && d.hotplug).map(d => {
        const parts = d.children || [];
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
