import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { surface } from "../helpers/surfaces.mjs";

const src = (p) => readFileSync(new URL("../../shell/modules/island/" + p, import.meta.url), "utf8");

test("every pill of the split island can be clicked: the input mask has a region for each", () => {
  const pills = src("IslandSplit.qml").match(/readonly property var pills: \[([^\]]*)\]/)[1].split(",").map((s) => s.trim()).filter(Boolean);
  const bar = surface("shell/modules/island/IslandBar.qml");
  const masked = new Set([...bar.matchAll(/Region \{ item: split\.pills\.length > (\d+) && split\.pills\[(\d+)\]\.visible && split\.pills\[\2\]\.enabled \? split\.pills\[\2\]\.inputTarget : null \}/g)]
    .filter((m) => m[1] === m[2]).map((m) => Number(m[2])));
  expect(pills.length).toBeGreaterThan(0);
  expect(masked.size).toBeGreaterThanOrEqual(pills.length);
  for (let i = 0; i < pills.length; i++) expect(masked.has(i)).toBe(true);
});
