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

const read = (p) => readFileSync(resolve(root, p), "utf8");
const lin = (c) => (c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4));
const ratioOf = (a, b) => (Math.max(lin(a), lin(b)) + 0.05) / (Math.min(lin(a), lin(b)) + 0.05);
function token(name) {
  const m = themeSrc.match(new RegExp(`property color ${name}: Qt\\.rgba\\(([0-9.]+), [0-9.]+, [0-9.]+, Settings\\.reduceTransparency \\? 1 : contrast \\? ([0-9.]+) : ([0-9.]+)\\)`));
  expect(m, name).not.toBeNull();
  return { grey: Number(m[1]), hc: Number(m[2]), normal: Number(m[3]) };
}
function inkAlpha(name) {
  const m = themeSrc.match(new RegExp(`property color ${name}: Qt\\.rgba\\(1, 1, 1, contrast \\? [0-9.]+ : ([0-9.]+)\\)`));
  expect(m, name).not.toBeNull();
  return Number(m[1]);
}
function worstOnWhite(grey, alpha, sheen) {
  const glow = sheen * 0.45;
  const ground = glow + (grey * alpha + (1 - alpha)) * (1 - glow);
  return Math.min(...["textSecondary", "textTertiary", "textDim"].map((n) => {
    const a = inkAlpha(n);
    return ratioOf(a + ground * (1 - a), ground);
  }));
}

test("menu glass keeps every ink at 4.5:1 over a white window with nothing blurred, sheen included", () => {
  const m = themeSrc.match(/level === "menu"\) return \{ tint: (\w+), rim: edge\(1\), sheen: ([0-9.]+)/);
  expect(m).not.toBeNull();
  const tint = token(m[1]);
  expect(worstOnWhite(tint.grey, tint.normal, Number(m[2]))).toBeGreaterThanOrEqual(4.5);
  expect(tint.hc).toBeGreaterThanOrEqual(0.96);
});

test("the expanded island breathes (76-80 %) yet keeps 4.5:1 on white; the resting notch stays deep; high contrast 96 %+", () => {
  for (const name of ["notchGlassMid", "notchGlassBottom"]) {
    const t = token(name);
    expect(t.normal, name).toBeGreaterThanOrEqual(0.76);
    expect(t.normal, name).toBeLessThanOrEqual(0.80);
    expect(t.hc, name).toBeGreaterThanOrEqual(0.96);
    expect(worstOnWhite(t.grey, t.normal, 0), name).toBeGreaterThanOrEqual(4.5);
  }
  expect(token("glassIsland").normal).toBeGreaterThanOrEqual(0.86);
});

test("floating containers are G2 glass; nothing paints the old opaque menu fill", () => {
  for (const p of ["shell/components/ui/MenuSurface.qml", "shell/components/ActionMenu.qml", "shell/components/Tips.qml", "shell/components/ConfirmationDialog.qml", "shell/modules/assistant/ai/ModelPickerMenu.qml"]) {
    const src = read(p);
    expect(src, p).toMatch(/GlassCard \{[^}]*level: "menu"[^}]*edgeColor: Theme\.menuEdge/);
    expect(src, p).not.toContain("Theme.menuSurface");
    expect(src, p).not.toContain("Theme.glassSolid");
  }
  for (const p of ["shell/modules/lock/LockEvent.qml", "shell/modules/lock/LockNotifs.qml"]) {
    expect(read(p), p).toMatch(/GlassCard \{[\s\S]*?tint: Theme\.plated\(/);
    expect(read(p), p).not.toMatch(/color: Qt\.alpha\(Theme\.glassBlack, \w+\.plate\)/);
  }
});

test("the glass shader takes colours premultiplied (as Qt hands them over) and draws an optional crisp edge", () => {
  const frag = read("shell/shaders/glasscard.frag");
  expect(frag).toContain("vec4 edgeColor;");
  expect(frag).toContain("vec4 dst = tint;");
  expect(frag).toContain("over(edgeColor, vec4(0.0, 0.0, 0.0, darkRing))");
  expect(read("shell/components/GlassCard.qml")).toContain('property color edgeColor: "transparent"');
});
