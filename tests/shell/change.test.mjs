import { describe, expect, test } from "bun:test";
import { REASONS, SOURCES, details, isReason, isSource, request } from "../../shell/services/change.mjs";

describe("change: reason, source and refusal details", () => {
    test("enumerates all valid reasons and sources", () => {
        expect(REASONS).toEqual(["press", "key", "drag", "wheel", "typeahead", "select", "escape", "outside", "program"]);
        expect(SOURCES).toEqual(["person", "agent", "ipc"]);
        for (const r of REASONS) expect(isReason(r)).toBe(true);
        for (const s of SOURCES) expect(isSource(s)).toBe(true);
        expect(isReason("hover")).toBe(false);
        expect(isSource("root")).toBe(false);
    });

    test("details builds a cancellable record and normalizes invalid inputs", () => {
        const d = details("press", "person");
        expect(d.reason).toBe("press");
        expect(d.source).toBe("person");
        expect(d.cancelled).toBe(false);
        d.cancel();
        expect(d.cancelled).toBe(true);

        const fallback = details("bogus", "unknown");
        expect(fallback.reason).toBe("program");
        expect(fallback.source).toBe("person");
    });

    test("request commits when allowed and keeps old value when cancelled", () => {
        let value = false;
        const log = [];
        const ok = request(true, "key", "person", (v, d) => {
            log.push([v, d.reason, d.source]);
        }, v => { value = v; });
        expect(ok).toBe(true);
        expect(value).toBe(true);
        expect(log).toEqual([[true, "key", "person"]]);

        const refused = request(false, "program", "agent", (v, d) => {
            if (d.source === "agent") d.cancel();
        }, v => { value = v; });
        expect(refused).toBe(false);
        expect(value).toBe(true);
    });
});
