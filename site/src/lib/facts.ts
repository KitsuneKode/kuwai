import { readdirSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

export const repo = (path: string) => fileURLToPath(new URL(`../../../${path}`, import.meta.url));

export const version = readFileSync(repo("VERSION"), "utf8").trim();

const changelog = readFileSync(repo("CHANGELOG.md"), "utf8");
export const released = new RegExp(`^## ${version.replaceAll(".", "\\.")} — (\\d{4}-\\d{2}-\\d{2})$`, "m").exec(changelog)?.[1] ?? "";
if (!released) throw new Error(`CHANGELOG.md has no date for ${version}`);
const next = changelog.split(/^## /m).find((part) => part.startsWith("Unreleased")) ?? "";
export const upcoming = [...next.matchAll(/^### (.+)$/gm)].map((m) => m[1]);
export const coming = (heading: string) => upcoming.includes(heading);

export const themes = readdirSync(repo("themes"), { withFileTypes: true })
  .filter((d) => d.isDirectory() && !/^personal\s*=\s*true/m.test(readFileSync(repo(`themes/${d.name}/theme.toml`), "utf8"))).length;

export const scenes = (JSON.parse(readFileSync(repo("tests/ui/scenes.json"), "utf8")).scenes as unknown[]).length;

export const holdSeconds = Number(/holdMs: Settings\.holdDuration \|\| (\d+)/.exec(readFileSync(repo("shell/config/Theme.qml"), "utf8"))![1]) / 1000;

const keyRows = readFileSync(repo("docs/manual/keybindings.md"), "utf8").split("\n").filter((line) => line.startsWith("| `"));

export function shortcut(keys: string): string {
  const row = keyRows.find((line) => line.split("|")[1].includes(`\`${keys}\``));
  if (!row) throw new Error(`docs/manual/keybindings.md has no ${keys}: the home page shows it`);
  return keys;
}
