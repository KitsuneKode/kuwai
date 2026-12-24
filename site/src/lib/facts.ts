import { readdirSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const repo = (path: string) => fileURLToPath(new URL(`../../../${path}`, import.meta.url));

export const version = readFileSync(repo("VERSION"), "utf8").trim();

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
