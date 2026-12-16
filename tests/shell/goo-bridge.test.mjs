import { describe, expect, test } from "bun:test";
import { readFileSync, statSync } from "node:fs";
import { surface } from "../helpers/surfaces.mjs";

const root = new URL("../../", import.meta.url);
const read = (/** @type {string} */ f) => readFileSync(new URL(f, root), "utf8");
const frag = read("shell/shaders/goobridge.frag");
const goo = read("shell/components/GooBridge.qml");
const bar = surface("shell/modules/island/IslandBar.qml");

/** @param {string} src @param {string} open */
function blocks(src, open) {
  const out = [];
  let at = src.indexOf(open);
  while (at >= 0) {
    let depth = 0, i = src.indexOf("{", at);
    const start = i;
    for (; i < src.length; i++) {
      if (src[i] === "{") depth++;
      else if (src[i] === "}" && --depth === 0) break;
    }
    out.push(src.slice(start, i + 1));
    at = src.indexOf(open, i);
  }
  return out;
}

describe("the shader", () => {
  test("joins the notch and a squircle with a smooth minimum", () => {
    expect(frag).toMatch(/float smin\(float a, float b, float k\)/);
    expect(frag).toMatch(/float sdSquircle\(/);
    expect(frag).toMatch(/float sdNotch\(/);
    expect(frag).toMatch(/smin\(dn, db, k\)/);
  });
  test("the join's size follows bridge", () => {
    expect(frag).toMatch(/clamp\(bridge, 0\.0, 1\.0\) \* reach/);
  });
  test("ships its pack", () => {
    expect(statSync(new URL("shell/shaders/goobridge.frag.qsb", root)).size).toBeGreaterThan(0);
    expect(goo).toContain('Qt.resolvedUrl("../shaders/goobridge.frag.qsb")');
  });
});

describe("the wrapper", () => {
  test("draws nothing at rest", () => {
    expect(goo).toContain("(bridge > 0.01 && bridge < 0.99) || dropHot");
    expect(goo).toMatch(/visible: width > 2 && height > 2 && allowed && moving/);
  });
  test("decorative joins are off with reduced motion and on battery; a drop target is not", () => {
    expect(goo).toContain("readonly property bool allowed: !decorative || (!Theme.reduceMotion && !onBattery)");
    expect(goo).toContain("UPower.onBattery");
  });
});

describe("the island", () => {
  test("the drop reach is a bridge, not a rectangle", () => {
    const reach = blocks(bar, "id: dropReach")[0] || "";
    expect(bar).toContain("id: dropReach");
    expect(bar).toMatch(/GooBridge \{[^}]*decorative: false/);
    expect(bar).toContain("dropHot: dropReach.hot");
    expect(bar).toContain("notchDrop.drag.x");
    expect(bar).toContain("Island.dragStage");
    expect(reach.length).toBeGreaterThan(0);
  });
  test("a pulled capsule joins the notch", () => {
    expect(bar).toContain("id: capsuleJoin");
    expect(bar).toMatch(/bridge: pill \? pill\.pullP : 0/);
  });
  test("a bridge is never part of the input mask", () => {
    for (const r of blocks(bar, "Region {")) {
      expect(r).not.toContain("capsuleJoin");
      expect(r).not.toContain("dropReach");
      expect(r).not.toContain("GooBridge");
    }
  });
  test("the test hook stages a drag with no pointer", () => {
    const hook = read("shell/modules/TestHook.qml");
    expect(hook).toContain("function dragOver(x: real, y: real, kind: string)");
    expect(read("shell/services/Island.qml")).toContain("property var dragStage: null");
    const scenes = JSON.parse(read("tests/ui/scenes.json")).scenes;
    expect(scenes.some((/** @type {any} */ s) => s.id === "island/drop-reach" && s.set.some((/** @type {any[]} */ x) => x[0] === "Island" && x[1] === "dragStage"))).toBe(true);
  });
});
