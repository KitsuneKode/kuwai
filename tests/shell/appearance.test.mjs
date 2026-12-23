import { describe, expect, test } from "bun:test";
import { readFileSync, readdirSync } from "node:fs";
import { DAY_GROUND, DAY_MARKS, DAY_PAPER, dayFill, dayInk, dayMark, dayMarkup, inkTurn, sunRead, wantsLight } from "../../shell/config/appearance.mjs";
import { colour, colourRoles, dark, light, over, ratio, source } from "../helpers/theme.mjs";
import { functions } from "../helpers/qml.mjs";

const SAME = new Set(("white pictureInk pictureInkSoft pictureChip pictureEdge pictureTag kuuInk desktop loginAccent nightBlue blueFill redFill tileInk inkOnLight "
    + "accentSeed accentDay accentGlide accentSoft accentFill themeBg themeFg wallInk").split(" "));
const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");
const key = c => ["r", "g", "b", "a"].map(k => c[k].toFixed(3)).join();
const GLASS = ["glassTint", "glassTintThick", "glassTintElevated", "glassIsland", "satelliteFill", "notchGlassMid", "notchGlassBottom", "notchFill", "floatFill",
    "glassBlack", "glassSolid", "cutout", "chip", "raisedGround"];
const INKS = ["textPrimary", "textSecondary", "textTertiary", "textDim", "clockInk"];
const TONES = ["red", "orange", "yellow", "green", "blue", "positive", "caution", "critical", "focus", "purple", "indigo", "gray", "cyan", "pink", "brown", "mint",
    "activityWorking", "activityDone", "activityWarning", "activityCritical", "redText", "accent", "accentLive", "accentText"];
const VARIANTS = [{}, { highContrast: true }, { reduceTransparency: true }];
const under = (t, wall) => GLASS.map(name => [name, over(t[name], wall)]);

describe("every Theme colour has a dark and a light value", () => {
    test("a role changes with the mode or is on the list of those that must not", () => {
        const d = dark(), l = light();
        const same = colourRoles.filter(name => key(d[name]) === key(l[name]));
        expect(same.sort()).toEqual([...SAME].sort());
    });
    test("no name reads as a signal handler, which QML never evaluates as a value", () => {
        const names = new Set([...source.matchAll(/^ {4}(?:readonly )?property \w+ (\w+):/gm)].map(m => m[1]));
        const handlers = [...names].filter(n => /^on[A-Z]/.test(n) && names.has(n[2].toLowerCase() + n.slice(3)));
        expect(handlers).toEqual([]);
    });
    test("the light greys are neutral", () => {
        const l = light();
        for (const name of [...GLASS, ...INKS, "platter", "track", "fill", "pill", "rowHover", "ghostHover", "tileRest", "tileHover", "card", "cardEdge", "menuEdge", "knob", "knobHover", "focusRing"])
            expect([l[name].g - l[name].r, l[name].b - l[name].r], name).toEqual([0, 0]);
    });
});

describe("light contrast over the darkest and the brightest wallpaper", () => {
    for (const settings of VARIANTS) for (const wall of ["#000000", "#ffffff"]) test(JSON.stringify(settings) + " " + wall, () => {
        const l = light(settings), strong = settings.highContrast;
        for (const [name, ground] of under(l, wall)) {
            for (const ink of INKS) expect(ratio(l[ink], ground), `${ink} on ${name}`).toBeGreaterThanOrEqual(strong ? 5.5 : 4.5);
            for (const tone of TONES) expect(ratio(l[tone], ground), `${tone} on ${name}`).toBeGreaterThanOrEqual(strong ? 6 : 4.4);
            for (const part of ["fill", "focusRing"]) expect(ratio(l[part], ground), `${part} on ${name}`).toBeGreaterThanOrEqual(3);
        }
    });
    test("text survives a hovered row, a tile and a chip in its own tone", () => {
        const l = light();
        const island = over(l.glassIsland, "#808080");
        for (const wash of ["rowHover", "ghostHover", "tileRest", "tileHover", "pill", "card", "platter"])
            for (const ink of INKS) expect(ratio(l[ink], over(l[wash], island)), `${ink} on ${wash}`).toBeGreaterThanOrEqual(4.5);
        for (const tone of TONES) expect(ratio(l[tone], over({ ...l[tone], a: l.tintNotice }, over(l.card, island))), tone).toBeGreaterThanOrEqual(4.1);
    });
    test("raised parts, switches and thumbs", () => {
        const l = light(), paper = over(l.glassIsland, "#808080");
        for (const part of ["raised", "raisedLit", "thumb", "trough", "cardTop", "cardFoot"])
            for (const ink of INKS) expect(ratio(l[ink], over(l[part], paper)), `${ink} on ${part}`).toBeGreaterThanOrEqual(4.5);
    });
    test("what is written on a solid fill", () => {
        const l = light();
        const paper = over(l.glassIsland, "#808080");
        expect(ratio(l.fillInk, over(l.fill, paper))).toBeGreaterThanOrEqual(7);
        expect(ratio(l.accentInk, l.accent)).toBeGreaterThanOrEqual(4.5);
        for (const tone of ["red", "orange", "yellow", "green", "blue", "purple", "indigo", "pink"]) expect(ratio(l.inkOnFill(l[tone]), l[tone]), tone).toBeGreaterThanOrEqual(4.5);
        for (const name of Object.keys(l.tileTones)) expect(ratio(l.tileInk, l.tileTones[name]), name).toBeGreaterThanOrEqual(3);
    });
    test("white marks have a dark copy, coloured ones stay", () => {
        const copies = readdirSync(new URL("../../shell/assets/brands/day/", import.meta.url)).map(f => f.replace(".svg", "")).sort();
        expect(copies).toEqual([...DAY_MARKS].sort());
        expect(dayMark("file:///a/shell/assets/brands/openai.svg")).toBe("file:///a/shell/assets/brands/day/openai.svg");
        for (const url of ["file:///a/shell/assets/brands/claude.svg", "file:///a/shell/assets/brands/tiles/openai.svg", "file:///usr/share/icons/openai.svg", ""]) expect(dayMark(url)).toBe(url);
        for (const name of copies) expect(read("shell/assets/brands/day/" + name + ".svg"), name).not.toMatch(/fill="#(fff|f0eee6|fbf0df)/i);
    });
    test("code and links in rendered text turn readable", () => {
        const html = dayMarkup('<pre style="background-color:#1b1b1f; color:#e6e6e6"><span style="color:#ff9cac">if</span></pre>');
        const [ground, plain, word] = html.match(/#[0-9a-f]{6}/gi);
        expect(ratio(plain, ground)).toBeGreaterThanOrEqual(7);
        expect(ratio(word, ground)).toBeGreaterThanOrEqual(4.5);
    });
    test("any theme accent and every agent colour turns readable", () => {
        for (const seed of ["#0a84ff", "#ffd60a", "#ffffff", "#66c7ff", "#a48bff", "#ffad4a", "#123456"]) {
            expect(ratio(dayInk(seed), DAY_GROUND), seed).toBeGreaterThanOrEqual(4.5);
            expect(ratio(dayInk(seed, true), DAY_GROUND), seed).toBeGreaterThanOrEqual(7);
            expect(ratio(dayFill(seed), DAY_PAPER), seed).toBeGreaterThanOrEqual(3);
        }
        const tints = light().brandTint;
        for (const name in tints) expect(ratio(tints[name], DAY_GROUND), name).toBeGreaterThanOrEqual(4.5);
    });
});

describe("dark stays readable", () => {
    test("inks over a white wallpaper, on the glass that holds text", () => {
        const d = dark();
        for (const name of ["glassIsland", "satelliteFill", "notchGlassMid", "notchGlassBottom", "notchFill", "floatFill", "glassBlack", "glassSolid", "cutout", "chip"])
            for (const ink of ["textPrimary", "textSecondary", "textTertiary", "textDim"]) expect(ratio(d[ink], over(d[name], "#ffffff")), `${ink} on ${name}`).toBeGreaterThanOrEqual(4.5);
    });
    test("lock, screensaver and greeter hold the night", () => {
        const theme = read("shell/config/Theme.qml");
        expect(theme).toContain("readonly property bool light: wantsLight && !covered");
        expect(theme).toContain("readonly property bool wantsLight: !inGreeter && ");
        expect(read("shell/services/Daylight.qml")).toContain("readonly property bool covered: Saver.locked || Saver.showing");
    });
});

describe("the switch", () => {
    test("dark by default; auto follows the sun", () => {
        expect(wantsLight("dark", true)).toBe(false);
        expect(wantsLight(undefined, true)).toBe(false);
        expect(wantsLight("light", false)).toBe(true);
        expect(wantsLight("auto", false)).toBe(false);
        expect(wantsLight("auto", true)).toBe(true);
        const setting = JSON.parse(read("shell/config/settings-schema.json")).settings.find(s => s.key === "appearance");
        expect(setting.default).toBe("dark");
        expect(setting.enum).toEqual(["dark", "light", "auto"]);
    });
    test("reads kuwai.sun_schedule and ignores anything else", () => {
        expect(sunRead('ok\n{"phase":"day","rise":6.1,"set":18.2,"boundary":"2026-12-23:day"}').phase).toBe("day");
        expect(sunRead("")).toBeNull();
        expect(sunRead('{"phase":"noon"}')).toBeNull();
    });
    test("inks turn in the middle of the fade and end exactly on both ends", () => {
        expect([inkTurn(0), inkTurn(0.4), inkTurn(0.5), inkTurn(0.6), inkTurn(1)]).toEqual([0, 0, 0.5, 1, 1]);
    });
    test("the turn reads its inputs, not a binding that may not have caught up", () => {
        const turn = (wantsLight, covered, calm, reduceMotion = false) => {
            const T = { wantsLight, covered, light: !wantsLight, reduceMotion, day: 0.3, dayTurn: { started: false, stop() {}, start() { this.started = true; } } };
            functions("shell/config/Theme.qml", ["turnDay"], T).turnDay(calm);
            return T.dayTurn.started ? ["fade", T.dayTurn.to] : ["jump", T.day];
        };
        expect(turn(true, false, true)).toEqual(["fade", 1]);
        expect(turn(false, false, true)).toEqual(["fade", 0]);
        expect(turn(true, true, false)).toEqual(["jump", 0]);
        expect(turn(true, false, false)).toEqual(["jump", 1]);
        expect(turn(true, false, true, true)).toEqual(["jump", 1]);
    });
    test("one eased number moves everything; reduced motion and a covered screen jump", () => {
        const theme = read("shell/config/Theme.qml");
        expect(theme).toMatch(/if \(!calm \|\| reduceMotion\) \{ day = to; return; \}/);
        expect(theme).toContain("onCoveredChanged: turnDay(false)");
    });
    test("no surface asks which mode it is in", () => {
        const files = [...new Bun.Glob("shell/{modules,components}/**/*.qml").scanSync(new URL("../../", import.meta.url).pathname)];
        expect(files.length).toBeGreaterThan(100);
        for (const f of files) expect(read(f), f).not.toMatch(/Theme\.(light|day|inkDay)\b/);
    });
});
