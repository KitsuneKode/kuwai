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

/** @param {string | null | undefined} uuid */
export function isHidUuid(uuid) {
    const u = String(uuid || "").trim().toLowerCase();
    return u.startsWith("00001124-") || u.startsWith("00001812-");
}

/** @param {string[] | null | undefined} uuids */
export function hasHidUuid(uuids) {
    if (!Array.isArray(uuids)) return false;
    return uuids.some(isHidUuid);
}

/**
 * Only auto-trust devices that are neither HID-typed by icon nor advertising HID/HOGP UUIDs.
 * @param {{ icon?: string, uuids?: string[] } | null | undefined} d
 * @param {string[] | null | undefined} [extraUuids]
 */
export function mayAutoTrust(d, extraUuids) {
    if (!d) return false;
    if (/(input|keyboard|mouse|hid)/i.test(String(d.icon || ""))) return false;
    if (hasHidUuid(d.uuids) || hasHidUuid(extraUuids)) return false;
    return true;
}

/**
 * Plain-English description for a Bluetooth AuthorizeService UUID.
 * @param {string | null | undefined} uuid
 * @param {string} name
 */
export function serviceCopy(uuid, name) {
    const u = String(uuid || "").trim().toLowerCase();
    const who = name || "this device";
    if (isHidUuid(u)) return "Allow " + who + " to act as a keyboard or mouse?";
    if (u.startsWith("0000110a-") || u.startsWith("0000110b-") || u.startsWith("0000110d-") || u.startsWith("0000111e-") || u.startsWith("00001108-"))
        return "Let " + who + " play or record audio?";
    if (u.startsWith("00001105-") || u.startsWith("00001106-"))
        return "Let " + who + " send or receive files?";
    if (u.startsWith("00001115-") || u.startsWith("00001116-") || u.startsWith("00001117-"))
        return "Let " + who + " share a network connection?";
    if (u.startsWith("0000112f-") || u.startsWith("00001132-"))
        return "Let " + who + " access contacts or messages?";
    if (u) return "Allow " + who + " to use Bluetooth service " + u.slice(0, 8) + "?";
    return "Allow " + who + " to pair and connect?";
}
