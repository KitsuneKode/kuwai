import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { wheelVolumeStep, nextVolume, NOTCH_WHEEL_UNIT } from "../../shell/modules/island/notchWheel.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

describe("wheel on the notch adjusts volume cleanly without jumping", () => {
  test("accumulates sub-notch deltas until a full notch", () => {
    let r = wheelVolumeStep(0, 40, false);
    expect(r).toEqual({ acc: 40, steps: 0 });
    r = wheelVolumeStep(r.acc, 40, false);
    expect(r).toEqual({ acc: 80, steps: 0 });
    r = wheelVolumeStep(r.acc, 40, false);
    expect(r).toEqual({ acc: 0, steps: 1 });
  });

  test("respects mouse natural scrolling", () => {
    expect(wheelVolumeStep(0, NOTCH_WHEEL_UNIT, false).steps).toBe(1);
    expect(wheelVolumeStep(0, NOTCH_WHEEL_UNIT, true).steps).toBe(-1);
    expect(wheelVolumeStep(0, -NOTCH_WHEEL_UNIT, true).steps).toBe(1);
  });

  test("quantizes and clamps volume between 0 and 1.5", () => {
    expect(nextVolume(0.5, 1)).toBe(0.55);
    expect(nextVolume(0.5, -2)).toBe(0.4);
    expect(nextVolume(0.02, -1)).toBe(0);
    expect(nextVolume(1.48, 2)).toBe(1.5);
  });

  test("IslandRest yields wheel over workspace pills and never blocks DropShelf", () => {
    const rest = read("shell/modules/island/IslandRest.qml");
    const surface = read("shell/modules/island/IslandSurface.qml");
    expect(rest).toContain("NotchWheel.wheelVolumeStep");
    expect(rest).toContain("!Settings.notchWheelVolume || rest.pillsHovered || rest.overItem(pills, wheel.x, wheel.y)");
    expect(rest).toContain("volume: Settings.notchWheelVolume");
    expect(read("shell/modules/island/LiveWheel.qml")).toContain("if (volume && !Live.up && Math.abs(ad.y) >= Math.abs(ad.x)) { wheel.accepted = false; return; }");
    expect(rest).toContain("acceptedButtons: Qt.NoButton");
    expect(surface).toContain("id: notchDrop");
    expect(surface).toContain('keys: ["text/uri-list", "text/plain');
  });
});
