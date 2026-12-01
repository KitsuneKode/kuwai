import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { execSync } from "node:child_process";
import { join } from "node:path";

const ROOT = join(import.meta.dir, "..", "..");
const files = execSync("git ls-files 'shell/*.mjs' 'shell/**/*.mjs'", { cwd: ROOT, encoding: "utf8" })
    .split("\n").filter(Boolean);
const code = line => line.replace(/\/\/.*$/, "").replace(/'(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|`(?:[^`\\]|\\.)*`/g, '""');

test("no module-level const or let is used above its declaration", () => {
    const bad = [];
    for (const f of files) {
        const lines = readFileSync(join(ROOT, f), "utf8").split("\n").map(code);
        lines.forEach((line, i) => {
            const m = line.match(/^(?:export\s+)?(?:const|let)\s+([A-Za-z_$][\w$]*)\s*=/);
            if (!m) return;
            const use = new RegExp(`(^|[^\\w$.])${m[1].replace(/\$/g, "\\$")}(?![\\w$])`);
            const at = lines.slice(0, i).findIndex(l => use.test(l));
            if (at >= 0) bad.push(`${f}:${at + 1} uses ${m[1]}, declared at line ${i + 1}`);
        });
    }
    expect(bad).toEqual([]);
});
