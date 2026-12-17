import { describe, expect, test } from "bun:test";
import { spawnSync } from "node:child_process";
import { join } from "node:path";
import { createRegistry } from "../../shell/services/controlsRegistry.mjs";

const ROOT = join(import.meta.dir, "..", "..");

describe("formal state-machine verification (bin/kuwai-verify-states)", () => {
    test("proves all invariants across six state machines and catches every seeded mutation", () => {
        const res = spawnSync(join(ROOT, "bin/kuwai-verify-states"), ["--self-test", "--json"], {
            cwd: ROOT,
            encoding: "utf8",
        });
        expect(res.status).toBe(0);
        const data = JSON.parse(res.stdout);
        expect(data.ok).toBe(true);
        expect(data.totalStates).toBe(data.results.reduce((sum, r) => sum + r.uniqueStates, 0));
        expect(data.totalTransitions).toBe(data.results.reduce((sum, r) => sum + r.exploredTransitions, 0));
        expect(data.results.map(r => [r.uniqueStates, r.exploredTransitions])).toEqual([
            [915, 1864],
            [49, 360],
            [82, 322],
            [160, 24],
            [2304, 0],
            [20, 160],
        ]);
        expect(data.results.map(r => r.name)).toEqual([
            "actConfirm",
            "displayRollback",
            "dismiss",
            "controlsRegistry",
            "idleLadder",
            "lockLifecycle",
        ]);
        for (const r of data.results) expect(r.ok).toBe(true);
        expect(data.selfTests.map(s => s.property)).toEqual([
            "replay_consumed", "original_snapshot_clobbered", "escape_leaked_below_top",
            "secret_leaked_in_snapshot", "lock_guarantee_broken",
            "holdsUnlocked_left_steps", "stay_survives_manual_lock", "displays_kept_locked_screens_on",
            "incorrect_consumption", "lock_lost",
        ]);
        expect(data.selfTests.at(-2).counterexample).toEqual(["fill", "approve", "consume"]);
        expect(data.selfTests.at(-1).counterexample).toEqual(["lock", "shell_crash"]);
        for (const s of data.selfTests) expect(s.caught).toBe(true);
    });

    test("lock blocks even approved direct and batch mutations", () => {
        const registry = createRegistry();
        let calls = 0;
        registry.register({
            surface: "settings", panel: "settings", name: "Control A", actions: ["toggle"],
            confirm: "Change setting", invokeAction: () => { calls++; return true; },
        });
        const steps = [{ ref: "Control A", action: "toggle" }];
        const opts = { locked: true, approved: true };
        expect(registry.invoke("Control A", "toggle", {}, "agent", opts)).toMatchObject({ ok: false, code: "privacy_locked" });
        expect(registry.act(steps, "agent", { approved: true, blocked: () => opts.locked }))
            .toMatchObject({ ok: false, error: "locked", done: 0 });
        expect(calls).toBe(0);
        expect(registry.act(steps, "agent", { approved: true }).ok).toBe(true);
        expect(calls).toBe(1);
    });
});
