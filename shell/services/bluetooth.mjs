// @ts-check

/** @param {{ name?: string, deviceName?: string, address?: string } | null | undefined} d */
export function label(d) {
    if (!d) return "";
    return d.name || d.deviceName || d.address || "";
}

/** @param {{ name?: string, deviceName?: string, icon?: string } | null | undefined} d */
export function named(d) {
    if (!d) return false;
    const n = d.name || d.deviceName || "";
    if (n !== "" && !/^([0-9A-F]{2}[-:_]){5}[0-9A-F]{2}$/i.test(n)) return true;
    const ic = String(d.icon || "");
    return /(audio|headphone|headset|input|mouse|keyboard|phone|gaming|speaker|computer)/i.test(ic);
}

/** @param {{ name?: string, deviceName?: string, address?: string } | null | undefined} d */
export function searchText(d) {
    if (!d) return "";
    const parts = [label(d)];
    if (d.address && parts[0] !== d.address) parts.push(d.address);
    return parts.join(" ");
}
