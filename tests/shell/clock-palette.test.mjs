import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import {
  BASE, MODES, MOST, TARGET, clockInk, contrast, fromOklch, greyLum, luminance, modeOf, ratio, shadeFor, toOklch, wantsDark, zoneStats
} from "../../shell/modules/lock/clockPalette.mjs";
import { surface } from "../helpers/surfaces.mjs";

const read = (/** @type {string} */ f) => readFileSync(new URL("../../" + f, import.meta.url), "utf8");
const rgb = (/** @type {number} */ r, /** @type {number} */ g, /** @type {number} */ b) => ({ r: r / 255, g: g / 255, b: b / 255 });

const ACCENTS = {
  blue: rgb(10, 132, 255), red: rgb(255, 40, 30), green: rgb(40, 220, 80), magenta: rgb(240, 30, 220),
  yellow: rgb(255, 230, 0), teal: rgb(0, 200, 190), grey: rgb(128, 128, 128)
};
const WALLS = {
  snow: { bright: 0.99, dim: 0.86, mood: rgb(236, 242, 250) },
  dunes: { bright: 0.93, dim: 0.62, mood: rgb(224, 186, 140) },
  meadow: { bright: 0.78, dim: 0.35, mood: rgb(120, 170, 80) },
  dusk: { bright: 0.62, dim: 0.18, mood: rgb(180, 90, 120) },
  split: { bright: 1, dim: 0, mood: rgb(128, 128, 128) },
  night: { bright: 0.16, dim: 0.02, mood: rgb(14, 18, 40) },
  black: { bright: 0, dim: 0, mood: rgb(0, 0, 0) }
};

function measured(/** @type {any} */ ink, /** @type {number} */ bright, /** @type {number} */ dim, base = BASE, most = MOST) {
  const lum = luminance(ink);
  if (ink.dark) return Math.min(ratio(lum, greyLum(dim * (1 - base))), ratio(lum, greyLum(bright * (1 - base))));
  const shade = shadeFor(lum, bright, base, most, TARGET);
  return ratio(lum, greyLum(bright * (1 - base) * (1 - shade)));
}

describe("OKLCH", () => {
  test("round trips sRGB", () => {
    for (const c of Object.values(ACCENTS)) {
      const back = fromOklch(toOklch(c));
      expect(Math.abs(back.r - c.r)).toBeLessThan(0.003);
      expect(Math.abs(back.g - c.g)).toBeLessThan(0.003);
      expect(Math.abs(back.b - c.b)).toBeLessThan(0.003);
    }
  });
  test("white and black sit at the ends", () => {
    expect(toOklch({ r: 1, g: 1, b: 1 }).L).toBeCloseTo(1, 3);
    expect(toOklch({ r: 0, g: 0, b: 0 }).L).toBeCloseTo(0, 3);
    expect(contrast({ r: 1, g: 1, b: 1 }, { r: 0, g: 0, b: 0 })).toBeCloseTo(21, 3);
  });
  test("out-of-gamut chroma is pulled back in, never clipped into another hue", () => {
    const c = fromOklch({ L: 0.9, C: 0.4, h: 145 });
    for (const v of [c.r, c.g, c.b]) { expect(v).toBeGreaterThanOrEqual(0); expect(v).toBeLessThanOrEqual(1); }
    expect(c.g).toBeGreaterThan(c.r);
  });
});

describe("the ground under the clock", () => {
  test("shadeFor is the ground's own rule: none over a dark wall, more over a bright one", () => {
    expect(shadeFor(1, 0.1, BASE, MOST, TARGET)).toBe(0);
    const s = shadeFor(1, 1, BASE, MOST, TARGET);
    expect(s).toBeGreaterThan(0);
    expect(ratio(1, greyLum(1 * (1 - BASE) * (1 - s)))).toBeGreaterThanOrEqual(TARGET);
  });
  test("dark ink needs no shade", () => {
    expect(shadeFor(0.01, 0.95, BASE, MOST, TARGET)).toBe(0);
  });
  test("zoneStats reads the brightest 5 %, the darkest 5 % and the mood", () => {
    const px = [];
    for (let i = 0; i < 100; i++) { const v = i < 50 ? 20 : 240; px.push(v, v, v, 255); }
    const z = zoneStats(px);
    expect(z.bright).toBeCloseTo(240 / 255, 3);
    expect(z.dim).toBeCloseTo(20 / 255, 2);
    expect(z.mood.r).toBeCloseTo(130 / 255, 3);
    expect(zoneStats([])).toEqual({ bright: 0, dim: 0, mood: { r: 0, g: 0, b: 0 } });
  });
});

describe("every mode reaches 4.5:1", () => {
  for (const mode of MODES) {
    for (const [wall, w] of Object.entries(WALLS)) {
      for (const [name, accent] of Object.entries(ACCENTS)) {
        test(`${mode} · ${wall} · ${name}`, () => {
          const ink = clockInk({ mode, accent, mood: w.mood, bright: w.bright, dim: w.dim });
          expect(ink.contrast).toBeGreaterThanOrEqual(TARGET);
          expect(measured(ink, w.bright, w.dim)).toBeGreaterThanOrEqual(TARGET);
        });
      }
    }
  }
  test("a sweep of walls, accents and scrims never falls under", () => {
    let worst = 99;
    for (const mode of MODES)
      for (let bright = 0; bright <= 1.0001; bright += 0.05)
        for (let dim = 0; dim <= bright + 1e-9; dim += 0.1)
          for (const base of [0, 0.22, 0.4])
            for (const accent of Object.values(ACCENTS)) {
              const ink = clockInk({ mode, accent, mood: accent, bright, dim, base });
              worst = Math.min(worst, measured(ink, bright, dim, base));
            }
    expect(worst).toBeGreaterThanOrEqual(TARGET);
  });
});

describe("what each mode looks like", () => {
  test("bright snow takes deep ink; a night sky takes a light tint", () => {
    for (const mode of MODES) {
      expect(clockInk({ mode, accent: ACCENTS.blue, ...WALLS.snow }).dark).toBe(true);
      expect(clockInk({ mode, accent: ACCENTS.blue, ...WALLS.night }).dark).toBe(false);
    }
  });
  test("a split zone keeps light ink and lets the ground darken it", () => {
    const ink = clockInk({ mode: "auto", accent: ACCENTS.blue, ...WALLS.split });
    expect(ink.dark).toBe(false);
    expect(ink.shade).toBeGreaterThan(0);
  });
  test("a dark wall needs no shade at all", () => {
    expect(clockInk({ mode: "auto", accent: ACCENTS.blue, ...WALLS.night }).shade).toBe(0);
  });
  test("crisp is a warm white, and a near-neutral ink", () => {
    const light = clockInk({ mode: "crisp", accent: ACCENTS.magenta, ...WALLS.night });
    expect(light.r).toBeGreaterThanOrEqual(light.b);
    expect(toOklch(light).C).toBeLessThan(0.02);
    expect(toOklch(light).L).toBeGreaterThan(0.95);
    const ink = clockInk({ mode: "crisp", accent: ACCENTS.magenta, ...WALLS.snow });
    expect(toOklch(ink).C).toBeLessThan(0.02);
  });
  test("theme follows the accent's hue, on light and dark walls", () => {
    for (const accent of [ACCENTS.blue, ACCENTS.red, ACCENTS.green]) {
      const hue = toOklch(accent).h;
      for (const w of [WALLS.night, WALLS.snow]) {
        const ink = toOklch(clockInk({ mode: "theme", accent, ...w }));
        const d = Math.abs(((ink.h - hue + 540) % 360) - 180);
        expect(d).toBeLessThan(12);
        expect(ink.C).toBeGreaterThan(0.02);
      }
    }
  });
  test("auto is softer than theme and takes the wallpaper's mood", () => {
    const auto = toOklch(clockInk({ mode: "auto", accent: ACCENTS.red, ...WALLS.night }));
    const theme = toOklch(clockInk({ mode: "theme", accent: ACCENTS.red, ...WALLS.night }));
    expect(auto.C).toBeLessThan(theme.C);
    const meadow = clockInk({ mode: "auto", accent: ACCENTS.red, mood: rgb(60, 140, 50), bright: 0.2, dim: 0.05 });
    const d = Math.abs(((toOklch(meadow).h - toOklch(rgb(60, 140, 50)).h + 540) % 360) - 180);
    expect(d).toBeLessThan(15);
  });
  test("a grey accent and a grey wall give a near-neutral auto tint", () => {
    expect(toOklch(clockInk({ mode: "auto", accent: ACCENTS.grey, mood: ACCENTS.grey, bright: 0.2, dim: 0.05 })).C).toBeLessThan(0.01);
  });
  test("unknown modes are auto; nothing sampled yet is a dark wall", () => {
    expect(modeOf("neon")).toBe("auto");
    expect(clockInk({ mode: "neon" }).mode).toBe("auto");
    const first = clockInk({});
    expect(first.dark).toBe(false);
    expect(first.contrast).toBeGreaterThanOrEqual(TARGET);
  });
  test("dark ink is chosen only when it holds against the darkest part", () => {
    expect(wantsDark(0.8, 0.95, BASE, TARGET)).toBe(true);
    expect(wantsDark(0.1, 0.95, BASE, TARGET)).toBe(false);
    expect(wantsDark(0.05, 0.2, BASE, TARGET)).toBe(false);
  });
});

describe("the lock and login use it", () => {
  test("LockFace and GreeterView ink the clock from the palette", () => {
    for (const f of ["shell/modules/lock/LockFace.qml", "shell/modules/lock/GreeterView.qml"]) {
      const src = read(f);
      expect(src).toContain('import "clockPalette.mjs" as ClockPalette');
      expect(src).toContain("ClockPalette.clockInk(");
      expect(src).toContain("Settings.lockClockColor");
      expect(src).toMatch(/ink: (view\.clockInk|face\.ink)/);
    }
  });
  test("ClockGround shares the shade rule and reads the zone's range", () => {
    const g = read("shell/modules/lock/ClockGround.qml");
    expect(g).toContain("ClockPalette.shadeFor(");
    expect(g).toContain("ClockPalette.zoneStats(");
    expect(g).toMatch(/property real dim/);
    expect(g).toMatch(/property color mood/);
  });
  test("the setting exists, is offered and reaches the login screen", () => {
    const schema = JSON.parse(read("shell/config/settings-schema.json"));
    const e = schema.settings.find((/** @type {any} */ s) => s.key === "lockClockColor");
    expect(e.default).toBe("auto");
    expect(e.enum).toEqual(["auto", "theme", "crisp"]);
    expect(e.section).toBe("saver");
    expect(read("shell/config/Settings.qml")).toContain('readonly property string lockClockColor: value("lockClockColor")');
    const panel = surface("shell/modules/island/SettingsPanel.qml");
    expect(panel).toContain('key: "lockClockColor"');
    expect(panel).toContain('Settings.set("lockClockColor", id)');
    expect(read("greeter/sync")).toContain('"lockClockColor"');
    expect(read("shell/services/GreeterSync.qml")).toContain("Settings.lockClockColor");
  });
});
