import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { surface } from "../helpers/surfaces.mjs";

const ROOT = resolve(import.meta.dir, "../..");
const read = p => readFileSync(resolve(ROOT, p), "utf8");

test("a T3 run that ends while you're locked is seen, so the screens it held go off (docs/states/agents.md)", () => {
    const t3 = read("shell/services/T3Code.qml");
    expect(t3).toMatch(/running: root\.away && root\.running > 0\n\s+onTriggered: root\.read\(\)/);
    expect(read("shell/services/Caffeine.qml")).toContain("T3Code.running > 0");
});

test("the wait under 'Needs you' counts while something waits, from the moment it starts", () => {
    const agents = read("shell/services/Agents.qml");
    expect(agents).toMatch(/running: root\.tally\.limited > 0 \|\| root\.tally\.needs > 0 \|\| root\.desktopFeed\.length > 0\s+triggeredOnStart: true\s+onTriggered: root\.now = Date\.now\(\)/);
});

test("the capsule blooms on a new ask by its key, not by a longer list (docs/states/agents.md)", () => {
    const split = surface("shell/modules/island/IslandSplit.qml");
    expect(split).toContain("IslandCarousel.asksGrew(askKeys, keys)");
    expect(split).not.toContain("askList.length > lastAskList.length");
});
