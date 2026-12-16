import { readFileSync } from "node:fs";

const ROOT = new URL("../../", import.meta.url);
export const SURFACES = JSON.parse(readFileSync(new URL("surfaces.json", import.meta.url), "utf8"));

export function surfaceFiles(path) {
    const bare = path.replace(/^(\.\.\/)+/, "");
    const key = bare.startsWith("shell/") ? bare : "shell/" + bare;
    return [key, ...(SURFACES[key] || [])];
}

export function surface(path) {
    return surfaceFiles(path).map(f => readFileSync(new URL(f, ROOT), "utf8")).join("\n");
}
