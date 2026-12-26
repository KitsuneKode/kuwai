// @ts-check
import { bytes, fromMiB } from "./sizes.mjs";

export const APPS = 5;
export const SWAP_NOTE = 100e6;
export const SMALLEST = 50e6;

/** @typedef {{app: string, mb: number, swapMb?: number, count: number}} AppMemory */
/** @typedef {{label: string, bytes: number, detail: string, kind: "app" | "compressed" | "free" | "rest"}} Part */

/**
 * Memory in use, split by what holds it: the biggest apps (what each can't drop, from bin/kuwai-activity --by-app),
 * the swap the kernel keeps compressed in memory (zram, zswap), what the kernel holds back from MemAvailable though
 * nothing uses it, and everything else (the kernel, drivers, other users' services). The parts never add up to more
 * than is in use: one that would is cut to what is left.
 * @param {AppMemory[]} apps biggest first
 * @param {number} used bytes in use (MemTotal − MemAvailable)
 * @param {number} packed bytes the compressed swap takes in memory
 * @param {number} held bytes it holds before packing
 * @param {number} [spare] bytes the kernel keeps ready (heldBack in systemstats.mjs)
 * @returns {Part[]}
 */
export function parts(apps, used, packed, held, spare = 0) {
    let left = Math.max(0, Number(used) || 0);
    /** @type {Part[]} */
    const out = [];
    const take = (/** @type {number} */ n) => {
        const v = Math.min(left, Math.max(0, Number(n) || 0));
        left -= v;
        return v;
    };
    for (const a of (Array.isArray(apps) ? apps : []).slice(0, APPS)) {
        const v = take(fromMiB(a.mb));
        if (v <= 0) continue;
        const swap = fromMiB(a.swapMb || 0);
        out.push({ label: String(a.app || ""), bytes: v, kind: "app",
            detail: [a.count === 1 ? "1 process" : (a.count || 0) + " processes", swap >= SWAP_NOTE ? bytes(swap) + " more swapped out" : ""]
                .filter(w => w !== "").join(" · ") });
    }
    const z = take(packed);
    if (z >= SMALLEST)
        out.push({ label: "Compressed", bytes: z, kind: "compressed",
            detail: held > z ? bytes(held) + " of swapped memory, packed" : "swapped memory, packed" });
    else left += z;
    const s = take(spare);
    if (s >= SMALLEST)
        out.push({ label: "Kept ready", bytes: s, kind: "free", detail: "free, but Linux counts it as in use" });
    else left += s;
    if (left >= SMALLEST)
        out.push({ label: "Everything else", bytes: left, kind: "rest", detail: "the kernel, drivers and the system's services" });
    return out;
}
