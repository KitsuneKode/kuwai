import { expect, test } from "bun:test";
import { kept, lostMinutes, read, turn, words } from "../../shell/services/gpuTrip.mjs";

const min = 60000;
const report = more => read(JSON.stringify({ desktop: false, apps: ["steam"], cardW: 9, leftWh: 40, drawW: 24, ...more }));

test("a trip ends only after five minutes at the plug", () => {
    let k = turn(kept(""), "out", 0);
    expect(k.told).toBe(false);
    k = { told: true, inAt: 0 };
    expect(turn(k, "out", 1)).toEqual({ told: true, inAt: 0 });
    k = turn(k, "in", 10 * min);
    expect(turn(k, "in", 12 * min).inAt).toBe(10 * min);
    expect(turn(k, "out", 14 * min).told).toBe(true);
    expect(turn(k, "out", 15 * min).told).toBe(false);
});

test("what was kept survives a restart, and nonsense is a new trip", () => {
    expect(kept(JSON.stringify({ told: true, inAt: 5 }))).toEqual({ told: true, inAt: 5 });
    for (const bad of ["", null, "[", "{}", "null", '{"told":"yes"}']) expect(kept(bad)).toEqual({ told: false, inAt: 0 });
});

test("nothing is said without somebody to name", () => {
    for (const none of ["", "{}", "null", "x", '{"desktop":false,"apps":[]}']) expect(read(none)).toBe(null);
});

test("the cost is the battery time the card takes, or nothing when it isn't known", () => {
    expect(lostMinutes(report())).toBe(60);
    expect(lostMinutes(report({ cardW: 1, drawW: 12, leftWh: 40 }))).toBe(20);
    for (const m of [{ cardW: null }, { leftWh: 0 }, { drawW: 0 }, { cardW: 23 }, { cardW: 0.6, drawW: 40 }]) expect(lostMinutes(report(m))).toBe(0);
});

test("it says who, what it costs and what ends it", () => {
    const say = (r, names, next = "battery") => words(r, { names, next }).detail.replace(/\u00a0/g, " ");
    expect(say(report(), ["Steam"])).toBe("Steam uses it. Close it to save about 1 h");
    expect(say(report(), ["Steam", "Blender"])).toBe("Steam and Blender use it. Close them to save about 1 h");
    expect(say(report(), ["Steam", "Blender", "OBS"])).toContain("Steam and 2 other apps use it");
    expect(say(report({ desktop: true, cardW: 0 }), [])).toBe("The desktop runs on it. Log out and in to save battery");
    expect(say(report({ desktop: true }), [], "docked")).toBe("The desktop runs on it. Set Graphics to Automatic and log out to save about 1 h");
});
