import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { agentStackSummary, arrangeStacks, distinctMarks, stackTurns } from "../../shell/modules/island/islandCarousel.mjs";
import { surface } from "../helpers/surfaces.mjs";

const s = (key, agent, state) => ({ key, agent, state, title: key });
const split = surface("shell/modules/island/IslandSplit.qml");
const line = re => split.split("\n").find(l => re.test(l)) || "";
const pointer = /hover|near|overPills|heldOpen|reveal|containsMouse|Proximity/;

describe("the agents capsule: each provider once, the most used, no count", () => {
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
  test("the most used win a place over the first seen", () => {
    const marks = distinctMarks([s("1", "kiro", "working"), s("2", "devin", "working"), s("3", "devin", "working"),
                                 s("4", "claude", "working"), s("5", "claude", "working"), s("6", "codex", "working"), s("7", "codex", "working")], 3);
    expect(marks.map(m => m.agent).sort()).toEqual(["claude", "codex", "devin"]);
  });
  test("ordered by state, then by use", () => {
    const marks = distinctMarks([s("1", "codex", "working"), s("2", "claude", "done"), s("3", "claude", "done"), s("4", "devin", "error")], 3);
    expect(marks.map(m => m.agent)).toEqual(["devin", "codex", "claude"]);
  });
  test("the capsule draws the marks and the dot, never a number", () => {
    const pill = split.slice(split.indexOf("id: agentsPill"), split.indexOf("id: sysPill"));
    expect(pill.length).toBeGreaterThan(0);
    expect(pill).toContain("MarkStack");
    expect(pill).not.toMatch(/text: String\(split\.agentsSummary\.total\)|agentCount/);
  });
});

describe("what is out never depends on the pointer", () => {
  test("the budget, the lanes and what feeds them read no pointer state", () => {
    for (const re of [/readonly property int marks:/, /readonly property int perSide:/, /readonly property var arrangement:/,
                      /readonly property var activeKeys:/, /readonly property var priorityKeys:/]) {
      const l = line(re);
      expect(l).not.toBe("");
      expect(l).not.toMatch(pointer);
    }
    const demand = split.slice(split.indexOf("readonly property var demand:"), split.indexOf("})", split.indexOf("readonly property var demand:")));
    expect(demand).not.toMatch(pointer);
    expect(line(/readonly property bool shown:/)).not.toMatch(pointer);
  });
  test("the same data gives the same lanes, pointer over the island or not", () => {
    const keys = ["agents", "music", "sys", "limits", "custom", "caffeine"];
    const sides = { agents: -1, music: -1, sys: 1, limits: 1, custom: 1, caffeine: 1 };
    const away = arrangeStacks(keys, sides, 6, 6, 2, {});
    const over = arrangeStacks(keys, sides, 6, 6, 2, {});
    expect(over).toEqual(away);
    expect(Object.values(away.sides).filter(v => v === 1).length).toBeLessThanOrEqual(2);
  });
  test("hovering only pauses the turning stack; it never moves a capsule", () => {
    const base = { on: true, atRest: true, hovered: false, card: false, locked: false, off: false, saver: false, reduceMotion: false };
    expect(stackTurns(base)).toBe(true);
    expect(stackTurns({ ...base, hovered: true })).toBe(false);
    expect(line(/readonly property var arrangement:/)).toContain("stackFronts");
    expect(split).toMatch(/onTriggered: split\.stepStack\(side, 1\)/);
  });
  test("nothing is left of the dot that opened a panel of the rest", () => {
    expect(split).not.toMatch(/morePill|openOverflow|overflowSelection|"activities"/);
  });
});
