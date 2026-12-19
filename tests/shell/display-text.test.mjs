import { test, expect } from "bun:test";
import { readFileSync } from "node:fs";
import { change, perScreen, scales, workspace, frameTime } from "../../shell/config/displayText.mjs";

const schema = JSON.parse(readFileSync(new URL("../../shell/config/settings-schema.json", import.meta.url), "utf8"));
const qhd = "2560 × 1440";

test("adaptive is the shell default and leaves app rendering alone", () => {
    const value = key => schema.settings.find(s => s.key === key).default;
    expect(value("textRendering")).toBe("adaptive");
    expect(value("screenTextRendering")).toEqual([]);
    expect(value("appsFontRendering")).toBe("preserve");
    expect(value("appsUseKuwaiFonts")).toBe(false);
});

test("output preferences persist independently and follow removes just that output", () => {
    const acer = change([], "DP-3", "adaptive");
    const both = change(acer, "eDP-1", "smooth");
    expect(perScreen(both)["eDP-1"]).toBe("smooth");
    expect(perScreen(both)["DP-3"]).toBe("adaptive");
    expect(perScreen(both)["DP-4"]).toBeUndefined();
    expect(change(both, "eDP-1", "follow")).toEqual(acer);
    expect(change(acer, "DP-3", "follow")).toEqual([]);
    expect(change(both, "DP-3", "standard")).toEqual(["DP-3=standard", "eDP-1=smooth"]);
});

test("unknown modes, malformed connectors and inherited properties do not become settings", () => {
    const map = perScreen(["DP-3=other", "not a screen=adaptive", "x=smooth=standard"]);
    expect(Object.keys(map)).toEqual([]);
    expect(map.constructor).toBeUndefined();
    expect(change([], "DP-3=x", "smooth")).toEqual([]);
    expect(change([], "eDP-1", "bold")).toEqual([]);
});

test("the QHD preset retains 4/3 after switching to another scale", () => {
    for (const ratio of [1, 1.33333, 4/3, 1.3333334, 2]) {
        const opts = scales(ratio, qhd);
        expect(opts.map(o => Number(o.id))).toEqual([1, 1.25, 4/3, 1.5, 2]);
        expect(opts[2].label).toBe("1⅓×");
        expect(workspace(qhd, Number(opts[2].id))).toBe("1920 × 1080");
    }
    expect(scales(1.23456, "1920 × 1080").map(o => Number(o.id))).toEqual([1, 1.23456, 1.25, 1.5, 2]);
    expect(workspace(qhd, 1)).toBe(qhd);
    expect(workspace(qhd, 0)).toBe("");
});

test("the UI shows the refresh budget of the active mode", () => {
    expect(frameTime(200)).toBe("5 ms per frame");
    expect(frameTime(165)).toBe("6.06 ms per frame");
    expect(frameTime(120)).toBe("8.33 ms per frame");
    expect(frameTime(0)).toBe("");
});
