import { describe, expect, test } from "bun:test";
import { spawnSync } from "node:child_process";
import { join } from "node:path";

const ROOT = join(import.meta.dir, "..", "..");

describe("formal state-machine verification (bin/kuwai-verify-states)", () => {
    test("proves all invariants across all 5 state machines and catches all 5 seeded mutations", () => {
        const res = spawnSync(join(ROOT, "bin/kuwai-verify-states"), ["--self-test", "--json"], {
            cwd: ROOT,
            encoding: "utf8",
        });
        expect(res.status).toBe(0);
        const data = JSON.parse(res.stdout);
        expect(data.ok).toBe(true);
        expect(data.totalStates).toBeGreaterThanOrEqual(3000);
        expect(data.results.map(r => r.name)).toEqual([
            "actConfirm",
            "displayRollback",
            "dismiss",
            "controlsRegistry",
            "idleLadder",
        ]);
        for (const r of data.results) expect(r.ok).toBe(true);
        expect(data.selfTests.length).toBe(5);
        for (const s of data.selfTests) expect(s.caught).toBe(true);
    });
});
