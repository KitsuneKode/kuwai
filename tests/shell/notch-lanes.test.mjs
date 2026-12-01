import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { agentStackSummary, distinctMarks, heldLanes, stepHeld } from "../../shell/modules/island/islandCarousel.mjs";

const s = (key, agent, state) => ({ key, agent, state, title: key });

describe("the agents capsule: each provider once, no count", () => {
  test("Devin, Claude, Devin shows Devin and Claude, once each", () => {
    const sum = agentStackSummary([s("1", "devin", "working"), s("2", "claude", "working"), s("3", "devin", "working")], 0);
    expect(sum.avatars.map(a => a.agent)).toEqual(["devin", "claude"]);
  });
  test("more than three: the three most used, and one that needs you is always among them", () => {
    const items = [s("1", "claude", "working"), s("2", "claude", "working"), s("3", "codex", "working"), s("4", "codex", "working"),
                   s("5", "cursor", "working"), s("6", "cursor", "working"), s("7", "gemini", "needs")];
    const marks = distinctMarks(items, 3);
    expect(marks.length).toBe(3);
    expect(marks[0].agent).toBe("gemini");
    expect(new Set(marks.map(m => m.agent)).size).toBe(3);
  });
  test("ordered by state, then by use", () => {
    const marks = distinctMarks([s("1", "codex", "working"), s("2", "claude", "done"), s("3", "claude", "done"), s("4", "devin", "error")], 3);
    expect(marks.map(m => m.agent)).toEqual(["devin", "codex", "claude"]);
  });
});

describe("the lanes come from what is live, never from the pointer", () => {
  const demand = { agents: true, limits: true, music: true, caffeine: true, sys: true };
  test("agents on the left, one held item on the right, the rest held", () => {
    const l = heldLanes(demand, "", "");
    expect(l.sides).toEqual({ agents: -1, limits: 1 });
    expect(l.held).toEqual(["limits", "music", "caffeine", "sys"]);
    expect(l.overflow).toEqual(["music", "caffeine", "sys"]);
  });
  test("a warning leads; a critical one holds the carousel", () => {
    expect(heldLanes(demand, "warn", "music").current).toBe("music");
    expect(heldLanes(demand, "warn", "").current).toBe("sys");
    expect(heldLanes(demand, "crit", "music").current).toBe("sys");
    expect(heldLanes(demand, "crit", "music").pinned).toBe(true);
  });
  test("an item that went keeps nothing: the first held one shows", () => {
    expect(heldLanes({ limits: true }, "", "music").current).toBe("limits");
    expect(heldLanes({}, "", "music")).toEqual({ sides: {}, held: [], current: "", pinned: false, overflow: [] });
  });
  test("stepping wraps both ways; one item stays put", () => {
    const held = ["limits", "music", "sys"];
    expect(stepHeld(held, "limits", 1)).toBe("music");
    expect(stepHeld(held, "limits", -1)).toBe("sys");
    expect(stepHeld(["limits"], "limits", 1)).toBe("limits");
  });
  test("the arrangement is the same whether the pointer is over the island or not", () => {
    const src = readFileSync(new URL("../../shell/modules/island/IslandSplit.qml", import.meta.url), "utf8");
    const line = src.split("\n").find(l => /readonly property var arrangement:/.test(l)) || "";
    expect(line).toContain("IslandCarousel.heldLanes(");
    expect(line).not.toMatch(/hover|near|overPills|heldOpen|Proximity|leftEdge|rightEdge|Slots/);
    const demand = src.slice(src.indexOf("readonly property var demand:"), src.indexOf("})", src.indexOf("readonly property var demand:")));
    expect(demand).not.toMatch(/hover|near|overPills|heldOpen/);
    expect(heldLanes({ agents: true, music: true }, "", "music")).toEqual(heldLanes({ agents: true, music: true }, "", "music"));
  });
});
