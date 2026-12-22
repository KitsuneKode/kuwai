import { expect, test } from "bun:test";
import { beside, historyAfter, sectionsOf, step } from "../../shell/services/sections.mjs";

const ids = (name, hosts = true) => sectionsOf(name, hosts).map(s => s.id);
const go = (over) => historyAfter({ history: [], panel: "", name: "agents", sameScreen: true, hostsCenter: true, ...over });

test("what wants you and how the machine is are two strips", () => {
    expect(ids("agents")).toEqual(["notifications", "agents", "usage"]);
    expect(ids("notifications")).toEqual(ids("usage"));
    expect(ids("cleanup")).toEqual(["system", "cleanup"]);
    expect(ids("settings")).toEqual([]);
});

test("Notifications leaves the strip when the island doesn't host it", () => {
    expect(ids("agents", false)).toEqual(["agents", "usage"]);
    expect(ids("notifications", false)).toEqual([]);
});

test("a section beside the open one replaces it and keeps the way back", () => {
    expect(go({ panel: "notifications" })).toEqual([]);
    expect(go({ panel: "notifications", history: ["controls"] })).toEqual(["controls"]);
    expect(go({ panel: "usage", name: "system" })).toEqual(["usage"]);
    expect(beside("usage", "system", true)).toBe(false);
    expect(beside("usage", "usage", true)).toBe(false);
});

test("a panel from elsewhere can be gone back to; another screen starts afresh", () => {
    expect(go({ panel: "settings" })).toEqual(["settings"]);
    expect(go({ panel: "settings", sameScreen: false })).toEqual([]);
    expect(go({ from: "island" })).toEqual(["island"]);
    expect(go({ panel: "agents", history: ["controls"] })).toEqual([]);
});

test("stepping wraps, and an unknown section goes nowhere", () => {
    const list = sectionsOf("agents", true);
    expect(step(list, "usage", 1)).toBe("notifications");
    expect(step(list, "notifications", -1)).toBe("usage");
    expect(step(list, "agents", 1)).toBe("usage");
    expect(step(list, "settings", 1)).toBe("");
});
