import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { glyph } from "../../shell/config/icons.mjs";
import { TONES } from "../../shell/services/tileMarks.mjs";
import * as S from "../../shell/services/slow.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");
const said = x => S.read(JSON.stringify(x));

describe("why the computer is slow", () => {
    test("a finding keeps its sentence, its fix and its moments in milliseconds", () => {
        expect(said({ kind: "memory", say: "Chrome uses most of the memory (6 GB).", fix: { id: "show", label: "Show Chrome", key: "chrome" }, moments: [{ at: 1800000000, say: "Memory ran short" }] }))
            .toEqual({ kind: "memory", say: "Chrome uses most of the memory (6 GB).", fix: { id: "show", label: "Show Chrome", key: "chrome" }, moments: [{ at: 1800000000000, say: "Memory ran short" }] });
    });
    test("nothing wrong has no button", () => expect(said({ kind: "calm", say: "Nothing is slow." })).toEqual({ kind: "calm", say: "Nothing is slow.", fix: null, moments: [] }));
    test("an answer that can't be read is a failure, not an empty page", () => {
        for (const x of ["", "null", "[]", "{", '{"kind":"memory"}', '{"kind":"memory","say":""}']) expect(S.read(x)).toBe(null);
    });
    test("a fix this shell doesn't know is no button", () => {
        for (const fix of [{ id: "format", label: "Go" }, { id: "show" }, "show", 3]) expect(said({ kind: "disk", say: "Busy.", fix }).fix).toBe(null);
    });
    test("moments without a time or words are left out", () => {
        expect(said({ kind: "calm", say: "Fine.", moments: [null, {}, { at: "x", say: "a" }, { at: 5, say: "" }, { at: 5, say: "b" }] }).moments).toEqual([{ at: 5000, say: "b" }]);
    });
    test("every cause the helper names has a mark, and every mark is in the font", () => {
        const kinds = [...new Set([...read("lib/kuwai_slow.py").matchAll(/"kind": "([a-z-]+)"/g)].map(m => m[1]))];
        expect(kinds.length).toBeGreaterThan(9);
        for (const k of kinds) expect([k, S.mark(k).icon !== S.mark("nonsense").icon]).toEqual([k, true]);
        for (const k of kinds) expect(TONES).toContain(S.mark(k).tone);
        expect(S.icons().filter(n => !glyph(n))).toEqual([]);
    });
    test("every fix the helper offers is one the page can do", () => {
        const view = read("shell/modules/island/SlowView.qml");
        const ids = [...new Set([...read("lib/kuwai_slow.py").matchAll(/"id": "([a-z]+)", "label"/g)].map(m => m[1]))];
        expect(ids.length).toBeGreaterThan(4);
        for (const id of ids) {
            expect(said({ kind: "disk", say: "x", fix: { id, label: "Do it" } }).fix.id).toBe(id);
            if (id !== "show" && id !== "activity") expect(view).toContain('case "' + id + '"');
        }
    });
    test("nothing runs while the page is closed", () => {
        expect(read("shell/services/Slow.qml")).not.toContain("Timer");
        expect(read("shell/modules/island/SlowView.qml")).toContain("Component.onDestruction: Slow.leave()");
    });
});
