import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { functions } from "../helpers/qml.mjs";
import { surface } from "../helpers/surfaces.mjs";

const read = path => readFileSync(new URL("../../" + path, import.meta.url), "utf8");

function row(defaults, slot) {
    const scope = { key: "k", slot, Settings: { defaultOf: () => defaults } };
    scope.row = scope;
    return functions("shell/components/SettingsRow.qml", ["optionFor", "defaultText"], scope);
}
const segmented = options => ({ children: [{ children: [], options }] });

describe("the ↺ beside a changed setting names the default the way the row does", () => {
    test("a choice by its label, a switch as On or Off", () => {
        const s = segmented([{ id: "0", label: "None" }, { id: "180", label: "180 ms" }]);
        expect(row(180, s).defaultText()).toBe("180 ms");
        expect(row(true, { children: [] }).defaultText()).toBe("On");
        expect(row(false, { children: [] }).defaultText()).toBe("Off");
    });
    test("a list or a value no control shows says nothing rather than raw JSON", () => {
        expect(row([], segmented([{ id: "a", label: "A" }])).defaultText()).toBe("");
        expect(row(7, segmented([{ id: "5", label: "5" }])).defaultText()).toBe("");
        const src = read("shell/components/SettingsRow.qml");
        expect(src).not.toContain("JSON.stringify");
        expect(src).toContain('"Back to the default (" + resetMark.defaultLabel + ")" : "Back to the default"');
    });
    test("the screen picker is not a setting a ↺ could wipe for every screen", () => {
        const panel = surface("shell/modules/island/SettingsPanel.qml");
        expect(panel).not.toContain('key: "islandScreens"');
    });
});
