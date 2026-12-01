import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

describe("what the notch holds never depends on the pointer being over it", () => {
    test("split mode's capsule budget ignores hover and nearness", () => {
        const line = read("shell/modules/island/IslandSplit.qml").split("\n").find(l => /readonly property int marks:/.test(l)) || "";
        expect(line).not.toMatch(/hovered|near|overPills/);
    });
    test("the notch's mark budget ignores hover and nearness", () => {
        const line = read("shell/modules/island/IslandRest.qml").split("\n").find(l => /readonly property int markBudget:/.test(l)) || "";
        expect(line).not.toMatch(/hovered|near|marksOpen/);
    });
});
