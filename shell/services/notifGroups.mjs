// @ts-check
import { kindOf } from "./notifTriage.mjs";

/**
 * @typedef {import("./notifTriage.mjs").RouteItem & { time: number, bulk?: boolean, discard?: boolean }} GroupItem
 * @typedef {"needs-you" | "normal" | "ambient"} Bucket
 * @typedef {{ key: string, app: string, label: string, icon: string, items: GroupItem[], bucket: Bucket, latest: number, ghost?: boolean, count?: number }} Group
 * @typedef {{ key: string, app: string, label: string, icon: string, count: number, at: number, index: number }} Ghost
 */

/** @type {Bucket[]} */
export const BUCKETS = ["needs-you", "normal", "ambient"];
const NEEDS_YOU = ["critical", "call", "auth", "agent-needs", "agent-limit", "agent-error", "system", "warning"];
const AMBIENT = ["quiet", "low", "echo", "agent-done"];
const PASSIVE_NEWS = /\b(news|digest|newsletters?|rss|feeds?|reader)\b/i;
const UPDATES = " · Updates";

/** @param {GroupItem} i @returns {boolean} */
export function isUpdate(i) {
    return i.app === "Gmail" && (!!i.bulk || !i.replyable);
}

/** @param {GroupItem} i @returns {string} */
export function groupKeyOf(i) {
    return isUpdate(i) ? i.app + UPDATES : String(i.app || "");
}

/** @param {GroupItem} i @returns {Bucket} */
export function bucketOf(i) {
    const kind = kindOf(i);
    if (NEEDS_YOU.indexOf(kind) >= 0) return "needs-you";
    if (i.bulk || isUpdate(i) || AMBIENT.indexOf(kind) >= 0 || PASSIVE_NEWS.test(String(i.app || ""))) return "ambient";
    return "normal";
}

/** @param {Bucket} b @returns {number} */
export function bucketRank(b) {
    const r = BUCKETS.indexOf(b);
    return r < 0 ? 1 : r;
}

/** @param {Group} a @param {Group} b @returns {number} */
export function compareGroups(a, b) {
    return bucketRank(a.bucket) - bucketRank(b.bucket) || b.latest - a.latest;
}

/**
 * Notifications grouped (an app, or Gmail's humans and its updates apart), newest first inside a group,
 * groups by [bucket, newest]; a ghost stands where a cleared group stood until its undo window ends.
 * @param {GroupItem[]} items newest first
 * @param {(i: GroupItem) => boolean} keep
 * @param {(i: GroupItem) => string} [iconOf]
 * @param {Ghost | null} [ghost]
 * @returns {Group[]}
 */
export function grouped(items, keep, iconOf, ghost) {
    /** @type {Map<string, Group>} */
    const map = new Map();
    for (const i of items || []) {
        if (i.discard || !keep(i)) continue;
        const key = groupKeyOf(i);
        let g = map.get(key);
        if (!g) {
            g = { key: key, app: String(i.app || ""), label: key, icon: iconOf ? iconOf(i) : "", items: [], bucket: "ambient", latest: 0 };
            map.set(key, g);
        }
        g.items.push(i);
        g.latest = Math.max(g.latest, Number(i.time) || 0);
        const b = bucketOf(i);
        if (bucketRank(b) < bucketRank(g.bucket)) g.bucket = b;
    }
    /** @type {Group[]} */
    const out = [...map.values()].sort(compareGroups);
    if (ghost && !map.has(ghost.key)) {
        const at = Math.max(0, Math.min(out.length, ghost.index));
        out.splice(at, 0, { key: ghost.key, app: ghost.app, label: ghost.label, icon: ghost.icon, items: [], bucket: "normal", latest: ghost.at, ghost: true, count: ghost.count });
    }
    return out;
}

/**
 * The ghost a cleared group leaves.
 * @param {Group} group
 * @param {Group[]} groups
 * @param {number} count how many went
 * @param {number} now
 * @returns {Ghost}
 */
export function ghostOf(group, groups, count, now) {
    return { key: group.key, app: group.app, label: group.label, icon: group.icon, count: count, at: now, index: Math.max(0, groups.findIndex(g => g.key === group.key)) };
}

/**
 * @param {GroupItem[]} before
 * @param {GroupItem[]} after
 * @param {GroupItem | null} gone
 * @param {boolean} kept
 * @returns {GroupItem | null}
 */
export function reselect(before, after, gone, kept) {
    const now = after || [];
    if (!gone) return now[0] || null;
    const shown = new Set(now);
    if (shown.has(gone)) return gone;
    if (kept) {
        const key = groupKeyOf(gone);
        const head = now.find(i => groupKeyOf(i) === key);
        if (head) return head;
    }
    const was = before || [];
    const at = was.indexOf(gone);
    if (at >= 0) {
        for (let i = at + 1; i < was.length; i++) if (shown.has(was[i])) return was[i];
        for (let i = at - 1; i >= 0; i--) if (shown.has(was[i])) return was[i];
    }
    return now[0] || null;
}

/** @param {number} n @returns {string} */
export function clearedText(n) {
    return n + " cleared";
}
