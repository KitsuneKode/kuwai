import { test, expect } from "bun:test";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { dark } from "../helpers/theme.mjs";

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
    return { hc: dark({ highContrast: true })[name].a, normal: dark()[name].a };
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

test("blueFill and redFill carry white ink at 4.5:1, at 7:1 with increased contrast", () => {
  for (const src of [themeSrc, authThemeSrc]) {
    for (const name of ["blueFill", "redFill"]) {
      const [, strong, plain] = src.match(new RegExp(`property color ${name}: contrast \\? "(#[0-9a-f]{6})" : "(#[0-9a-f]{6})"`));
      expect(contrast("#ffffff", plain), name).toBeGreaterThanOrEqual(4.5);
      expect(contrast("#ffffff", strong), name).toBeGreaterThanOrEqual(7);
    }
    expect(src).toContain("function fillFor(c)");
    expect(src).toMatch(/readonly property color accentFill: fillFor\(accent(Seed)?\)/);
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
  return { grey: dark()[name].r, hc: dark({ highContrast: true })[name].a, normal: dark()[name].a };
}
function inkAlpha(name) {
  return dark()[name].a;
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
  const menu = dark().materialSpec("menu");
  expect(worstOnWhite(menu.tint.r, menu.tint.a, menu.sheen)).toBeGreaterThanOrEqual(4.5);
  expect(dark({ highContrast: true }).materialSpec("menu").tint.a).toBeGreaterThanOrEqual(0.96);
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
  for (const p of ["shell/components/ui/MenuSurface.qml", "shell/components/Tips.qml", "shell/modules/assistant/ai/ModelPickerMenu.qml"]) {
    const src = read(p);
    expect(src, p).toMatch(/GlassCard \{[^}]*level: (?:surface\.within \? "solid" : "menu"|"menu"|"solid")[^}]*edgeColor: Theme\.menuEdge/);
    expect(src, p).not.toContain("Theme.menuSurface");
    expect(src, p).not.toContain("Theme.glassSolid");
  }
  const question = read("shell/components/ConfirmationDialog.qml");
  expect(question).toMatch(/background: Ui\.MenuSurface \{[^}]*within: true/);
  expect(question).not.toMatch(/Theme\.(menuSurface|glassSolid)/);
  for (const p of ["shell/modules/lock/LockEvent.qml", "shell/modules/lock/LockNotifs.qml"]) {
    expect(read(p), p).toMatch(/GlassCard \{[\s\S]*?tint: Theme\.plated\(/);
    expect(read(p), p).not.toMatch(/color: Qt\.alpha\(Theme\.glassBlack, \w+\.plate\)/);
  }
});

test("every menu is the same card, light and row", () => {
  for (const p of ["shell/components/ActionMenu.qml", "shell/components/TrayMenu.qml", "shell/components/ui/ContextMenu.qml"]) {
    const src = read(p);
    for (const part of ["MenuCard {", "MenuHighlight {", "MenuRow {", "ScrollFade {"]) expect(src, p).toContain(part);
    expect(src, p).not.toMatch(/GlassCard \{|MenuSurface \{|FluidHighlight \{|NumberAnimation \{[^}]*menuInMs/);
  }
  expect(read("shell/components/ui/MenuCard.qml")).toContain("MenuSurface { anchors.fill: parent; within: card.within }");
});

test("the glass shader takes colours premultiplied (as Qt hands them over) and draws an optional crisp edge", () => {
  const frag = read("shell/shaders/glasscard.frag");
  expect(frag).toContain("vec4 edgeColor;");
  expect(frag).toContain("vec4 dst = tint;");
  expect(frag).toContain("over(edgeColor, vec4(0.0, 0.0, 0.0, darkRing))");
  expect(read("shell/components/GlassCard.qml")).toContain('property color edgeColor: "transparent"');
});
