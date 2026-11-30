import { test, expect } from "bun:test";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";

const root = resolve(import.meta.dir, "../..");
const themeSrc = readFileSync(resolve(root, "shell/config/Theme.qml"), "utf8");
const authThemeSrc = readFileSync(resolve(root, "shell-auth/config/Theme.qml"), "utf8");

function luminance(hex) {
  const n = parseInt(hex.slice(1), 16);
  const c = [(n >> 16) & 255, (n >> 8) & 255, n & 255].map((v) => {
    const x = v / 255;
    return x <= 0.04045 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4);
  });
  return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
}

function contrast(a, b) {
  const la = luminance(a), lb = luminance(b);
  return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
}

test("4-step ascending glass opacity ladder in Theme.qml", () => {
  const grab = (name) => {
    const m = themeSrc.match(new RegExp(`property color ${name}:.*contrast \\? ([0-9.]+) : ([0-9.]+)`));
    expect(m).not.toBeNull();
    return { hc: Number(m[1]), normal: Number(m[2]) };
  };
  const base = grab("glassTint");
  const thick = grab("glassTintThick");
  const elev = grab("glassTintElevated");
  const island = grab("glassIsland");
  expect([base.normal, thick.normal, elev.normal, island.normal]).toEqual([0.74, 0.78, 0.82, 0.86]);
  expect(base.hc).toBeLessThanOrEqual(thick.hc);
  expect(thick.hc).toBeLessThanOrEqual(elev.hc);
  expect(elev.hc).toBeLessThanOrEqual(island.hc);
});

test("blueFill and redFill achieve >= 4.5:1 WCAG AA contrast with white ink", () => {
  for (const src of [themeSrc, authThemeSrc]) {
    const blue = src.match(/property color blueFill:\s*"(#[0-9a-fA-F]{6})"/);
    const red = src.match(/property color redFill:\s*"(#[0-9a-fA-F]{6})"/);
    expect(blue).not.toBeNull();
    expect(red).not.toBeNull();
    expect(contrast("#ffffff", blue[1])).toBeGreaterThanOrEqual(4.5);
    expect(contrast("#ffffff", red[1])).toBeGreaterThanOrEqual(4.5);
    expect(src).toContain("function fillFor(c)");
    expect(src).toContain("readonly property color accentFill: fillFor(accent)");
  }
});

test("RaisedButton uses accessible fill tokens in shell and shell-auth", () => {
  for (const p of ["shell/components/RaisedButton.qml", "shell-auth/components/RaisedButton.qml"]) {
    const src = readFileSync(resolve(root, p), "utf8");
    expect(src).toContain("Theme.redFill");
    expect(src).toContain("Theme.blueFill");
    expect(src).toContain("Theme.accentFill");
  }
});
