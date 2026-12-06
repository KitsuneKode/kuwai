import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { resolve as resolvePath } from "node:path";
import {
    parse,
    serialize,
    setOverride,
    clearScreen,
    resolve,
    showActivities,
    nextActivities,
} from "../../shell/config/islandScreens.mjs";

const ROOT = resolvePath(import.meta.dir, "../..");

describe("per-screen island overrides", () => {
    const globals = {
        islandRest: "minimal",
        islandTucked: false,
        islandStyle: "notch",
        islandSplit: true,
    };

    test("falls back to global defaults when no override is set", () => {
        const res = resolve("DP-3", globals, []);
        expect(res).toEqual({
            look: "minimal",
            rest: "minimal",
            tucked: false,
            shape: "notch",
            notch: true,
            split: true,
            activities: "all",
            overrides: {},
            customized: false,
        });
    });

    test("supports independent look, shape, split, and activities per monitor", () => {
        let list = [];
        list = setOverride(list, "eDP-1", "look", "hidden");
        list = setOverride(list, "eDP-1", "split", "off");
        list = setOverride(list, "eDP-1", "activities", "quiet");
        list = setOverride(list, "DP-3", "look", "full");
        list = setOverride(list, "DP-3", "shape", "floating");
        list = setOverride(list, "DP-3", "activities", "focused");

        const laptop = resolve("eDP-1", globals, list);
        expect(laptop.look).toBe("hidden");
        expect(laptop.tucked).toBe(true);
        expect(laptop.rest).toBe("minimal");
        expect(laptop.shape).toBe("notch");
        expect(laptop.notch).toBe(true);
        expect(laptop.split).toBe(false);
        expect(laptop.activities).toBe("quiet");
        expect(laptop.customized).toBe(true);

        const external = resolve("DP-3", globals, list);
        expect(external.look).toBe("full");
        expect(external.tucked).toBe(false);
        expect(external.rest).toBe("full");
        expect(external.shape).toBe("floating");
        expect(external.notch).toBe(false);
        expect(external.split).toBe(true);
        expect(external.activities).toBe("focused");
        expect(external.customized).toBe(true);
    });

    test("clearing one field or an entire screen removes only its entries", () => {
        let list = ["DP-3:look=full", "DP-3:shape=floating", "eDP-1:look=hidden"];
        list = setOverride(list, "DP-3", "shape", "default");
        expect(list).toEqual(["DP-3:look=full", "eDP-1:look=hidden"]);
        list = clearScreen(list, "DP-3");
        expect(list).toEqual(["eDP-1:look=hidden"]);
    });

    test("ignores malformed or invalid override entries safely", () => {
        const parsed = parse([
            "bad-entry",
            ":look=hidden",
            "eDP-1:look=bogus",
            "eDP-1:unknown=1",
            "bad screen!:look=hidden",
            "eDP-1:look=hidden",
            "eDP-1:look=full",
        ]);
        expect(serialize(parsed)).toEqual(["eDP-1:look=full"]);
    });

    test("showActivities and nextActivities handle all, focused, and quiet", () => {
        expect(showActivities("all", false)).toBe(true);
        expect(showActivities("focused", true)).toBe(true);
        expect(showActivities("focused", false)).toBe(false);
        expect(showActivities("quiet", true)).toBe(false);
        expect(nextActivities("all")).toBe("focused");
        expect(nextActivities("focused")).toBe("quiet");
        expect(nextActivities("quiet")).toBe("all");
    });

    test("settings-schema.json declares islandScreens as a validated string array", () => {
        const schema = JSON.parse(readFileSync(resolvePath(ROOT, "shell/config/settings-schema.json"), "utf8"));
        const entry = schema.settings.find(s => s.key === "islandScreens");
        expect(entry).toBeDefined();
        expect(entry.type).toBe("array");
        expect(entry.default).toEqual([]);
        expect(entry.restartScope).toBe("live");
    });
});
