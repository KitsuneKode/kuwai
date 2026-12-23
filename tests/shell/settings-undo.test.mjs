import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import * as H from "../../shell/config/settingsHistory.mjs";
const lib = readFileSync(new URL("../../shell/config/settingsSchema.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "");
const { changed } = new Function(lib + "\nreturn { changed };")();
const schema = JSON.parse(readFileSync(new URL("../../shell/config/settings-schema.json", import.meta.url), "utf8"));
const was = (key, value, had = true) => ({ key, had, value });

describe("undoing a setting", () => {
    test("two settings changed by one press come back together, newest first", () => {
        let l = H.push([], was("hoverDelay", 120), 1000);
        l = H.push(l, was("islandTucked", false, false), 9000);
        l = H.push(l, was("islandRest", "full"), 9020);
        const got = H.pop(l);
        expect(got.steps.map(s => s.key)).toEqual(["islandRest", "islandTucked"]);
        expect(got.list.map(s => s.key)).toEqual(["hoverDelay"]);
    });
    test("holding an arrow over one setting is one undo, back to where it began", () => {
        let l = [];
        for (let i = 0; i < 9; i++) l = H.push(l, was("textScale", 1 + i / 10), 1000 + i * 200);
        expect(H.pop(l)).toMatchObject({ list: [], steps: [{ value: 1 }] });
    });
    test("it never grows without end, and nothing to undo is nothing", () => {
        let l = [];
        for (let i = 0; i < 500; i++) l = H.push(l, was("k" + i, i), i * 5000);
        expect(l.length).toBeLessThanOrEqual(60);
        expect(H.pop([])).toEqual({ list: [], steps: [] });
        expect(H.label([], k => k)).toBe("");
    });
    test("it says what it would put back", () => {
        const l = H.push(H.push([], was("a", 1), 0), was("b", 1), 10);
        expect(H.label(l, k => k.toUpperCase())).toBe("2 settings");
        expect(H.label(l, () => "Style at rest")).toBe("Style at rest");
    });
});

describe("what Reset page and Reset all touch", () => {
    test("choices that differ, on that page, never a list or a name you made", () => {
        const own = { hoverDelay: 0, islandStyle: schema.settings.find(e => e.key === "islandStyle").default, lockFace: "night", launcherPins: ["a"], idleAllowApps: ["mpv"], weatherLocation: "Pune", bar: "waybar" };
        expect(changed(schema, own, "island")).toEqual(["hoverDelay"]);
        expect(changed(schema, own, "").sort()).toEqual(["hoverDelay", "lockFace"]);
    });
});
