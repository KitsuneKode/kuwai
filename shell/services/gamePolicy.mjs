/**
 * @param {{category?: string, app?: string}} item
 * @param {string[]} allowed
 * @param {boolean} muted
 */
export function gameInterrupt(item, allowed, muted) {
    if (muted) return false;
    return /^call(\.incoming)?$/i.test(item.category || "")
        || allowed.includes(String(item.app || "").trim().toLowerCase());
}

/**
 * @param {Array<{app: string, notification?: unknown, time: number, title: string, body: string, urgency: number}>} items
 * @param {{appName: string, summary: string, body: string, urgency: number, actions?: unknown[]}} n
 * @param {number} now
 */
export function steamTwin(items, n, now) {
    const steam = /^(steam|com\.valvesoftware\.steam)$/i;
    return steam.test(n.appName) && !n.actions?.length && items.some(i =>
        steam.test(i.app) && i.notification !== n && now - i.time < 2000
        && i.title === n.summary && i.body === n.body && i.urgency === n.urgency);
}
