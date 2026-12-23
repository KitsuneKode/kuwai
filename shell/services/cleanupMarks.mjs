// @ts-check
import { knownAgent } from "../config/agentRegistry.mjs";

/** @type {Readonly<Record<string, string>>} */
const ICONS = Object.freeze({ "npx-cache": "package", "playwright-browsers": "globe", refs: "folder", "aur-scratch": "wrench" });

/** @param {unknown} id @returns {{ agent: string, icon: string }} */
export function leftoverMark(id) {
    const key = String(id || "");
    const owner = key.replace(/-(versions|caches|caches-linked)$/, "");
    if (owner !== key && knownAgent(owner)) return { agent: owner, icon: "" };
    return { agent: "", icon: ICONS[key] || "broom" };
}
