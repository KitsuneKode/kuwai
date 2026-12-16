import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import * as V from "../../shell/services/voiceCommands.mjs";
import { surface } from "../helpers/surfaces.mjs";

const list = JSON.stringify([
  { area: "Screens", items: [{ say: "next monitor · previous monitor", does: "Focus the next or previous screen" }, { say: "monitor 2", does: "A screen by number" }] },
  { area: "Media and hardware", items: [{ say: "volume up · volume down", does: "Sound" }] },
  { area: "", items: [{ say: "orphan", does: "" }] },
  { area: "Empty", items: [] },
  "junk",
]);

test("the list from shuush keeps areas that have something to say, as plain text", () => {
  const g = V.parse(list);
  expect(g.map(x => x.area)).toEqual(["Screens", "Media and hardware"]);
  expect(V.count(g)).toBe(3);
  expect(V.parse("not json")).toEqual([]);
  expect(V.parse("{}")).toEqual([]);
  expect(V.parse(JSON.stringify([{ area: "A", items: [{ say: "x".repeat(500), does: 1 }] }]))[0].items[0].say.length).toBe(160);
});

test("search keeps the area headers of what matches, every word must match", () => {
  const g = V.parse(list);
  expect(V.rows(g, "").length).toBe(5);
  expect(V.rows(g, "volume")).toEqual([{ header: "Media and hardware" }, { say: "volume up · volume down", does: "Sound", area: "Media and hardware" }]);
  expect(V.rows(g, "screen number").map(r => r.say || r.header)).toEqual(["Screens", "monitor 2"]);
  expect(V.rows(g, "nothing like this")).toEqual([]);
});

test("Settings shows a few of each area's phrases", () => {
  expect(V.examples(V.parse(list)[0], 3)).toBe("“next monitor”, “previous monitor”, “monitor 2”");
});

test("the panel and the settings group read the list only through the service", () => {
  const root = new URL("../../shell/", import.meta.url);
  const panel = readFileSync(new URL("modules/island/CommandsPanel.qml", root), "utf8");
  const group = readFileSync(new URL("modules/island/DictationCommands.qml", root), "utf8");
  const svc = readFileSync(new URL("services/VoiceCommands.qml", root), "utf8");
  expect(panel).not.toMatch(/Process|execDetached/);
  expect(group).not.toMatch(/Process|execDetached/);
  expect(svc).toMatch(/timeout -k 1 5 shuush do list --json/);
  expect(svc).not.toMatch(/running: true/);
});

test("one state at a time: loading, unavailable, the list, or no matches", () => {
  const g = V.parse(list);
  expect(V.view("loading", [], "", 0)).toBe("loading");
  expect(V.view("", [], "", 0)).toBe("loading");
  expect(V.view("missing", [], "volume", 0)).toBe("unavailable");
  expect(V.view("stalled", [], "", 0)).toBe("unavailable");
  expect(V.view("ready", g, "", 3)).toBe("list");
  expect(V.view("stalled", g, "", 3)).toBe("list");
  expect(V.view("ready", g, "zzz", 0)).toBe("nomatch");
  expect(V.view("ready", g, "  ", 0)).toBe("list");
});

test("a missing helper and a stalled one say so in product words", () => {
  expect(V.stateAfter(3, 0)).toBe("missing");
  expect(V.stateAfter(124, 0)).toBe("stalled");
  expect(V.stateAfter(1, 0)).toBe("stalled");
  expect(V.stateAfter(124, 5)).toBe("ready");
  for (const st of ["missing", "stalled"]) {
    expect(V.problem(st)).toMatch(/^Voice commands aren't/);
    expect(V.problem(st)).not.toMatch(/shuush|voxtype|exit|timeout/i);
  }
  expect(V.problem("ready")).toBe("");
});

test("arrow keys step one row at a time and skip the area headers", () => {
  const rows = V.rows(V.parse(list), "");
  expect(rows.map(r => !!r.header)).toEqual([true, false, false, true, false]);
  expect(V.step(rows, -1, 1)).toBe(1);
  expect(V.step(rows, 1, 1)).toBe(2);
  expect(V.step(rows, 2, 1)).toBe(4);
  expect(V.step(rows, 4, 1)).toBe(4);
  expect(V.step(rows, 4, -1)).toBe(2);
  expect(V.step(rows, 1, -1)).toBe(1);
  expect(V.step([], -1, 1)).toBe(-1);
});

test("the panel loads from its own file, and the island offers no launcher over IPC", () => {
  const root = new URL("../../shell/", import.meta.url);
  const bar = surface("shell/modules/island/IslandBar.qml");
  const island = readFileSync(new URL("services/Island.qml", root), "utf8");
  expect(bar).toMatch(/Component \{ id: commandsPanel; Loader \{ focus: true; source: "CommandsPanel\.qml" \} \}/);
  expect(bar).not.toMatch(/CommandsPanel \{\}/);
  expect(island).not.toMatch(/function app\(/);
});

test("the panel types no raw pixel offsets and its search scales like its placeholder", () => {
  const panel = readFileSync(new URL("../../shell/modules/island/CommandsPanel.qml", import.meta.url), "utf8");
  expect(panel).not.toMatch(/\b(?:x|y|height|width): (?:20|40|47|63|64)\b/);
  expect(panel).not.toMatch(/- (?:40|47)\b/);
  expect(panel).toMatch(/font\.pixelSize: Theme\.sp\(Theme\.tTitle3\)/);
  expect(panel).toMatch(/maximumLineCount: 2/);
  expect(panel).not.toMatch(/flick\(/);
});
