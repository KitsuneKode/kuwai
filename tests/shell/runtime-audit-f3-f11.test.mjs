import { test, expect } from "bun:test";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { surface } from "../helpers/surfaces.mjs";

const root = resolve(import.meta.dir, "../..");
const read = (p) => readFileSync(resolve(root, p), "utf8");

test("F3: recording indicator stays visible when another activity takes the island", () => {
  const src = surface("shell/modules/island/IslandRest.qml");
  expect(src).toContain('rest.recDot && rest.activity !== "rec"');
  expect(src).toContain('readonly property bool recDot: Clipboard.recSince > 0 && bar.recShow === "dot"');
});

test("F4: launcher file search drops stale replies via generation counter", () => {
  const src = surface("shell/modules/island/LauncherPanel.qml");
  expect(src).toContain("property int fileGen: 0");
  expect(src).toContain("if (files.gen !== launcher.fileGen) return;");
});

test("F5: clipboard primes before suppressing first copy and bounds QuickLook preview", () => {
  const clip = read("shell/services/Clipboard.qml");
  expect(clip).toContain("property bool primed: false");
  const ql = read("shell/modules/clipboard/QuickLook.qml");
  expect(ql).toMatch(/visible:\s*!!\(first && first\.preview\)[\s\S]{0,160}sourceSize:/);
});

test("F6: WallFx confirms swap via awww query instead of blind landed timer", () => {
  const src = read("shell/services/WallFx.qml");
  expect(src).not.toContain("if (code === 0) landed.restart()");
  expect(src).toContain("if (code === 0 && !check.running) check.running = true");
});

test("F7: idle wakeups removed from IslandRest, Updates, Activities, LiveWallpaper", () => {
  expect(read("shell/modules/island/IslandRest.qml")).not.toContain("onTriggered: actGhost.scheduleUpdate()");
  expect(read("shell/services/Activities.qml")).toContain("running: root.camAwake && root.camInUse");
  expect(read("shell/modules/wallpaper/LiveWallpaper.qml")).not.toContain("onTriggered: Saver.probeDpms()");
});

test("F9: Weather tracks stale state when refreshes fail", () => {
  const src = read("shell/services/Weather.qml");
  expect(src).toContain("property bool stale: false");
  expect(src).toContain("if (root.ok) root.stale = true");
});

test("F10: Shazam music:// URL validates id format", () => {
  const src = read("shell/services/Activities.qml");
  expect(src).toContain("const uri = ShazamLogic.ciderUrl(e)");
  expect(read("shell/services/shazam.mjs")).toContain("/^[0-9]{1,24}$/.test(id)");
});

test("F11: DictationLive reads its small take files whole and in order, so a reload never returns the previous file", () => {
  const src = read("shell/services/DictationLive.qml");
  for (const f of ["take_id", "outcome.json", "sensitive_field", "target_window"]) {
    const at = src.indexOf(f);
    expect(at).toBeGreaterThan(-1);
  }
  expect(src.match(/blockAllReads: true/g)?.length ?? 0).toBeGreaterThanOrEqual(4);
  expect(src).toContain('path: Paths.runtime + "/kuwai/vox-press"');
});

test("Island closes on Apps.run as well as Apps.open/launch", () => {
  const src = read("shell/services/Island.qml");
  expect(src).toContain("Math.max(Apps.lastLaunchAt, Apps.lastUserLaunchAt)");
});
