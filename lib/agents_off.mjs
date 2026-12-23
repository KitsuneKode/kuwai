// @ts-check
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { cleanOff } from "../shell/config/agentRegistry.mjs";

/** @param {string[]} argv @param {Record<string, string | undefined>} env @returns {string[]} */
export function offAgents(argv, env) {
    const given = argv.find(a => a.startsWith("--off="));
    if (given !== undefined) return cleanOff(given.slice(6).split(","));
    try {
        const config = env.XDG_CONFIG_HOME || join(env.HOME || "", ".config");
        return cleanOff(JSON.parse(readFileSync(join(config, "kuwai/settings.json"), "utf8")).agentsHidden);
    } catch { return []; }
}
