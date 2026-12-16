import { describe, expect, test } from "bun:test";
import { recoverAfterRemoval, recoverByKey, recoverIndex } from "../../shell/services/focusRecovery.mjs";

describe("focusRecovery: next row, else previous row, else group fallback (-1)", () => {
    test("recoverIndex picks next row when focused row is removed in the middle", () => {
        expect(recoverIndex(1, 3)).toBe(1);
        expect(recoverIndex(0, 2)).toBe(0);
    });

    test("recoverIndex picks previous row when the last row is removed", () => {
        expect(recoverIndex(3, 3)).toBe(2);
        expect(recoverIndex(5, 2)).toBe(1);
    });

    test("recoverIndex skips disabled rows forward first, then backward", () => {
        expect(recoverIndex(1, 4, i => i === 1)).toBe(2);
        expect(recoverIndex(1, 3, i => i >= 1)).toBe(0);
        expect(recoverIndex(2, 3, i => i === 2)).toBe(1);
        expect(recoverIndex(0, 3, () => true)).toBe(-1);
    });

    test("recoverIndex returns -1 when list becomes empty or nothing was focused", () => {
        expect(recoverIndex(0, 0)).toBe(-1);
        expect(recoverIndex(-1, 5)).toBe(-1);
    });

    test("recoverAfterRemoval handles removal before, at, and after current", () => {
        expect(recoverAfterRemoval(2, 0, 3)).toBe(1);
        expect(recoverAfterRemoval(2, 3, 3)).toBe(2);
        expect(recoverAfterRemoval(1, 1, 2)).toBe(1);
        expect(recoverAfterRemoval(2, 2, 2)).toBe(1);
        expect(recoverAfterRemoval(0, 0, 0)).toBe(-1);
        expect(recoverAfterRemoval(1, 1, 3, i => i === 1)).toBe(2);
        expect(recoverAfterRemoval(1, 1, 2, i => i === 1)).toBe(0);
    });

    test("recoverByKey tracks surviving item or recovers to next/previous surviving neighbor", () => {
        expect(recoverByKey(["a", "b", "c"], ["b", "c"], 1)).toBe(0);
        expect(recoverByKey(["a", "b", "c"], ["a", "c"], 1)).toBe(1);
        expect(recoverByKey(["a", "b", "c"], ["a", "b"], 2)).toBe(1);
        expect(recoverByKey(["a", "b", "c", "d"], ["a", "d"], 1)).toBe(1);
        expect(recoverByKey(["a", "b", "c"], ["a", "c"], 1, i => i === 1)).toBe(0);
        expect(recoverByKey(["a"], [], 0)).toBe(-1);
    });
});
