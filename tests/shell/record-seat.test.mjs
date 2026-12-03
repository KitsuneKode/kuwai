import { test, expect } from "bun:test";
import { recordedScreens, recordShow, switchedScreens } from "../../shell/services/recordSeat.mjs";

const both = ["eDP-1", "DP-3"];

test("the recorded monitor comes from the marker, then the target, else every screen", () => {
  expect(recordedScreens(both, ["DP-3"], "the screen")).toEqual(["DP-3"]);
  expect(recordedScreens(both, ["HDMI-A-1"], "eDP-1")).toEqual(["eDP-1"]);
  expect(recordedScreens(both, [], "DP-3")).toEqual(["DP-3"]);
  expect(recordedScreens(both, [], "an area")).toEqual(both);
  expect(recordedScreens(both, ["DP-3", "eDP-1"], "")).toEqual(["DP-3", "eDP-1"]);
  expect(recordedScreens([], ["DP-3"], "DP-3")).toEqual([]);
});

const base = { recording: true, here: false, anyFree: true, controls: "away", reach: false, bare: false, away: false };

test("away: the recorded monitor shows a dot, the others the satellite", () => {
  expect(recordShow({ ...base, here: true })).toBe("dot");
  expect(recordShow({ ...base, here: true, reach: true })).toBe("dot");
  expect(recordShow({ ...base, here: false })).toBe("satellite");
});

test("away while following the active screen: reaching for the island shows the controls where the pointer is", () => {
  expect(recordShow({ ...base, here: true, follow: true })).toBe("dot");
  expect(recordShow({ ...base, here: true, follow: true, reach: true })).toBe("satellite");
  expect(recordShow({ ...base, here: false, follow: true })).toBe("satellite");
});

test("a take over two monitors is here on each of them", () => {
  const on = recordedScreens(["eDP-1", "DP-3", "HDMI-A-1"], ["eDP-1", "DP-3"], "");
  expect(on).toEqual(["eDP-1", "DP-3"]);
  expect(recordShow({ ...base, here: on.includes("DP-3") })).toBe("dot");
  expect(recordShow({ ...base, here: on.includes("HDMI-A-1") })).toBe("satellite");
});

test("away with one monitor: a dot until the pointer reaches for it", () => {
  expect(recordShow({ ...base, here: true, anyFree: false })).toBe("dot");
  expect(recordShow({ ...base, here: true, anyFree: false, reach: true })).toBe("satellite");
});

test("everywhere and reach", () => {
  expect(recordShow({ ...base, controls: "everywhere", here: true })).toBe("satellite");
  expect(recordShow({ ...base, controls: "reach", here: false })).toBe("dot");
  expect(recordShow({ ...base, controls: "reach", here: false, reach: true })).toBe("satellite");
  expect(recordShow({ ...base, controls: "typo", here: true })).toBe("dot");
});

test("nothing while not recording, locked, or with no island to hold a dot", () => {
  expect(recordShow({ ...base, recording: false })).toBe("none");
  expect(recordShow({ ...base, away: true })).toBe("none");
  expect(recordShow({ ...base, here: true, bare: true })).toBe("none");
  expect(recordShow({ ...base, here: false, bare: true })).toBe("satellite");
  expect(recordShow(null)).toBe("none");
});

test("a follow switch is a change between two known monitors", () => {
  expect(switchedScreens(["eDP-1"], ["DP-3"])).toBe(true);
  expect(switchedScreens(["DP-3", "eDP-1"], ["eDP-1", "DP-3"])).toBe(false);
  expect(switchedScreens([], ["DP-3"])).toBe(false);
  expect(switchedScreens(["DP-3"], [])).toBe(false);
});
