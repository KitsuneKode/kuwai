import { expect, test } from "bun:test";
import { AGENTS } from "../../shell/config/agentRegistryData.mjs";
import { leftoverMark } from "../../shell/services/cleanupMarks.mjs";

test("every agent's leftovers carry that agent's mark", () => {
    for (const a of AGENTS)
        for (const kind of ["-versions", "-caches", "-caches-linked"])
            expect(leftoverMark(a.id + kind)).toEqual({ agent: a.id, icon: "" });
});

test("shared leftovers carry an icon, and an unknown one never borrows an agent's mark", () => {
    expect(leftoverMark("npx-cache")).toEqual({ agent: "", icon: "package" });
    expect(leftoverMark("refs").agent).toBe("");
    expect(leftoverMark("claude")).toEqual({ agent: "", icon: "broom" });
    expect(leftoverMark("nobody-caches")).toEqual({ agent: "", icon: "broom" });
    expect(leftoverMark(undefined)).toEqual({ agent: "", icon: "broom" });
});
