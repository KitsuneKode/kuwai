import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import * as D from "../../shell/services/screenDim.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

describe("the dim level never reaches black", () => {
  test("levels clamp to the floor and the ceiling", () => {
    expect(D.clampLevel(0)).toBe(D.FLOOR);
    expect(D.clampLevel(-40)).toBe(D.FLOOR);
    expect(D.clampLevel(54.4)).toBe(D.FLOOR);
    expect(D.clampLevel(70.6)).toBe(71);
    expect(D.clampLevel(400)).toBe(D.CEIL);
    expect(D.FLOOR).toBeGreaterThanOrEqual(55);
  });
  test("junk falls back to the default", () => {
    for (const v of [NaN, "x", null, undefined, "", true, Infinity]) expect(D.clampLevel(v)).toBe(D.DEFAULT_LEVEL);
    expect(D.clampLevel("60")).toBe(60);
  });
  test("off is full gamma, on is the clamped level", () => {
    expect(D.gammaOf(false, 10)).toBe(100);
    expect(D.gammaOf(true, 10)).toBe(D.FLOOR);
    expect(D.gammaOf(true, 80)).toBe(80);
  });
  test("the slider's top turns it off", () => {
    expect(D.fromSlider(100)).toEqual({ on: false, level: D.DEFAULT_LEVEL });
    expect(D.fromSlider(98)).toEqual({ on: false, level: D.DEFAULT_LEVEL });
    expect(D.fromSlider(97)).toEqual({ on: true, level: D.CEIL });
    expect(D.fromSlider(20)).toEqual({ on: true, level: D.FLOOR });
    expect(D.fromSlider("nope").on).toBe(false);
  });
  test("labels", () => {
    expect(D.label(false, 70)).toBe("Off");
    expect(D.label(true, 70)).toBe("70 %");
  });
});

describe("hyprsunset gets arguments, never pasted text", () => {
  test("dim with night off: neutral temperature, the gamma, no identity", () => {
    expect(D.planArgs({ temperature: 6500, on: true, level: 70 })).toEqual(["6500", "70", "0"]);
  });
  test("both off: identity", () => {
    expect(D.planArgs({ temperature: 6500, on: false, level: 70 })).toEqual(["6500", "100", "1"]);
    expect(D.planArgs({ temperature: 6450, on: false, level: 70 })).toEqual(["6500", "100", "1"]);
  });
  test("night and dim together", () => {
    expect(D.planArgs({ temperature: 4200, on: true, level: 30 })).toEqual(["4200", String(D.FLOOR), "0"]);
  });
  test("temperatures are clamped", () => {
    expect(D.planArgs({ temperature: 12, on: false, level: 0 })[0]).toBe(String(D.WARM_MIN));
    expect(D.planArgs({ temperature: 99999, on: false, level: 0 })[0]).toBe("6500");
    expect(D.planArgs({ temperature: NaN, on: false, level: 0 })[0]).toBe("6500");
  });
  test("argv is sh -c SCRIPT sh then the three values", () => {
    const a = D.argv({ temperature: 4000, on: true, level: 60 });
    expect(a.slice(0, 4)).toEqual(["sh", "-c", D.SCRIPT, "sh"]);
    expect(a.slice(4)).toEqual(["4000", "60", "0"]);
    expect(D.SCRIPT).not.toMatch(/\$\{|`/);
    expect(D.SCRIPT).toMatch(/hyprctl hyprsunset gamma "\$2"/);
    expect(D.SCRIPT).toMatch(/\[ "\$3" = 1 \] && exit 0; systemctl --user start hyprsunset\.service/);
  });
});

describe("a held preset keeps light neutral and the dim choice for later", () => {
  test("held sends neutral, full gamma and identity whatever was asked", () => {
    expect(D.planArgs({ temperature: 3000, on: true, level: 60, held: true })).toEqual(["6500", "100", "1"]);
    expect(D.planArgs({ temperature: 6500, on: false, level: 60, held: true })).toEqual(["6500", "100", "1"]);
  });
  test("not held is unchanged", () => {
    expect(D.planArgs({ temperature: 3000, on: true, level: 60, held: false })).toEqual(D.planArgs({ temperature: 3000, on: true, level: 60 }));
  });
  test("the label says it's held and what comes back", () => {
    expect(D.heldLabel(true, true, 70)).toBe("Held · 70 %");
    expect(D.heldLabel(true, false, 70)).toBe("Held");
    expect(D.heldLabel(false, true, 70)).toBe("70 %");
  });
});

describe("state lives in Settings and the shell restores it", () => {
  const schema = JSON.parse(read("shell/config/settings-schema.json"));
  const entry = k => schema.settings.find(s => s.key === k);
  test("the schema bounds the level at the same floor", () => {
    expect(entry("screenDim")).toMatchObject({ type: "boolean", default: false });
    expect(entry("screenDimLevel")).toMatchObject({ type: "integer", min: D.FLOOR, max: D.CEIL, default: D.DEFAULT_LEVEL });
  });
  test("Display writes both keys and applies through screenDim.mjs", () => {
    const svc = read("shell/services/Display.qml");
    expect(svc).toMatch(/Settings\.set\("screenDimLevel", d\.level\)/);
    expect(svc).toMatch(/Settings\.set\("screenDim", d\.on\)/);
    expect(svc).toMatch(/warm\.command = ScreenDim\.argv\(\{ temperature: root\.temperature, on: root\.dimOn, level: root\.dimLevel, held: root\.nightHeld \}\)/);
  });
  test("a dimmed screen is restored at start without loading Display otherwise", () => {
    expect(read("shell/shell.qml")).toMatch(/readonly property var screenDimmer: Settings\.screenDim \? Display : null/);
  });
});
