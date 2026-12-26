import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { dark, light, over, ratio, theme as themeWith } from "../helpers/theme.mjs";

const GLASS = ["glassTint", "glassTintThick", "glassTintElevated", "glassIsland", "satelliteFill", "notchGlassMid", "notchGlassBottom", "notchFill", "floatFill",
    "glassBlack", "glassSolid", "cutout", "chip", "raisedGround"];
const TEXT = ["textPrimary", "textSecondary", "textTertiary", "textDim", "clockInk"];
const TONES = ["red", "orange", "yellow", "green", "blue", "positive", "caution", "critical", "focus", "purple", "indigo", "gray", "cyan", "pink", "brown", "mint",
    "activityWorking", "activityDone", "activityWarning", "activityCritical", "redText", "accent", "accentLive", "accentText"];
const WASHES = ["rowHover", "ghostHover", "tileRest", "tileHover", "pill", "card", "platter"];
const SEEDS = ["#0a84ff", "#ffd60a", "#ffffff", "#5e5ce6", "#123456", "#fc2e64"];

for (const [name, theme] of [["dark", dark], ["light", light]]) describe("increased contrast, " + name, () => {
    const strong = theme({ highContrast: true });
    test("no wallpaper shows through anything that holds text", () => {
        for (const glass of GLASS) expect(strong[glass].a, glass).toBe(1);
        for (const level of ["thin", "thick", "elevated", "island", "menu", "solid"]) {
            expect(strong.materialSpec(level).tint.a, level).toBe(1);
            expect(strong.materialSpec(level).sheen, level).toBe(0);
        }
        const plain = theme({ reduceTransparency: true });
        for (const glass of GLASS) expect(plain[glass].a, glass).toBe(1);
    });
    test("every text and tone reaches 7:1 on every ground", () => {
        for (const glass of GLASS) for (const ink of [...TEXT, ...TONES]) expect(ratio(strong[ink], strong[glass]), `${ink} on ${glass}`).toBeGreaterThanOrEqual(7);
    });
    test("text keeps 7:1 on a hovered row, a tile and a pill", () => {
        for (const wash of WASHES) for (const ink of TEXT) expect(ratio(strong[ink], over(strong[wash], strong.glassIsland)), `${ink} on ${wash}`).toBeGreaterThanOrEqual(7);
    });
    test("edges, rings, tracks and what is chosen reach 3:1", () => {
        for (const glass of GLASS) {
            for (const part of ["focusRing", "chosenEdge", "cardEdge", "menuEdge", "track", "fill", "switchOff", "switchOn"])
                expect(ratio(strong[part], strong[glass]), `${part} on ${glass}`).toBeGreaterThanOrEqual(3);
            for (let step = 0; step < 6; step++) expect(ratio(strong.edge(step), strong[glass]), `edge ${step} on ${glass}`).toBeGreaterThanOrEqual(3);
        }
        for (const track of ["switchOff", "switchOn"]) expect(ratio(strong.switchKnob, over(strong[track], strong.glassIsland)), track).toBeGreaterThanOrEqual(3);
        expect(ratio(strong.fill, over(strong.track, strong.glassIsland))).toBeGreaterThanOrEqual(3);
        expect(strong.focusRingW).toBeGreaterThan(theme().focusRingW);
    });
    test("any theme colour turns readable", () => {
        for (const accentSeed of SEEDS) {
            const t = themeWith({ day: strong.day, accentSeed }, { highContrast: true, appearance: strong.light ? "light" : "dark" });
            expect(ratio(t.legible(accentSeed), t.raisedGround), accentSeed).toBeGreaterThanOrEqual(7);
            expect(ratio("#ffffff", t.fillFor(accentSeed)), accentSeed).toBeGreaterThanOrEqual(7);
            expect(ratio(t.lively(accentSeed), t.raisedGround), accentSeed).toBeGreaterThanOrEqual(3);
        }
        for (const brand in strong.brandTint) expect(ratio(strong.brandTint[brand], strong.raisedGround), brand).toBeGreaterThanOrEqual(7);
    });
});

test("the ordinary look keeps its colours", () => {
    const d = dark();
    expect([d.red, d.green, d.blue].map(c => ["r", "g", "b"].map(k => Math.round(c[k] * 255)))).toEqual([[255, 69, 58], [48, 209, 88], [10, 132, 255]]);
    expect(d.edge(0).a).toBe(0.06);
    expect(d.chosenEdge.a).toBe(0);
    expect(light().chosenEdge.a).toBe(0);
});

test("the password prompt follows the same setting", () => {
    const auth = readFileSync(new URL("../../shell-auth/config/Theme.qml", import.meta.url), "utf8");
    for (const role of ["glassTint", "glassIsland", "notchFill", "notchGlassMid", "notchGlassBottom"])
        expect(auth, role).toMatch(new RegExp(`property color ${role}: Qt\\.rgba\\([^)]*contrast \\? 1 : `));
    const [, red] = auth.match(/property color red: contrast \? "(#[0-9a-f]{6})"/);
    expect(ratio(red, "#1c1c1e")).toBeGreaterThanOrEqual(7);
});
