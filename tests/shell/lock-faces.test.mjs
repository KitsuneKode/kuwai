import { describe, expect, test } from "bun:test";
import { readFileSync, readdirSync } from "node:fs";
import * as Faces from "../../shell/modules/lock/lockFaces.mjs";
import * as Depth from "../../shell/services/lockDepth.mjs";
import { clockInk, contrast } from "../../shell/modules/lock/clockPalette.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");
const schema = JSON.parse(read("shell/config/settings-schema.json"));
const entry = key => schema.settings.find(s => s.key === key);

describe("the lock's faces", () => {
    test("the settings file accepts every face, and each has a name and a reason", () => {
        expect(entry("lockFace").enum).toEqual(Faces.FACES.map(f => f.id));
        expect(entry("lockFace").default).toBe(Faces.FACES[0].id);
        for (const f of Faces.FACES) { expect(f.label).toMatch(/^[A-Z]/); expect(f.says.length).toBeGreaterThan(12); }
        expect(new Set(Faces.FACES.map(f => f.says)).size).toBe(Faces.FACES.length);
    });
    test("a face offers only rows that exist, and starts from a choice it offers", () => {
        for (const f of Faces.FACES) for (const row of f.rows) expect(Faces.CHOICES[row].map(c => c.id), f.id + " " + row).toContain(f.look[row]);
    });
    test("every change a person can make fits the settings file", () => {
        const list = Faces.FACES.flatMap(f => f.rows.map(r => f.id + ":" + r + "=" + Faces.CHOICES[r].at(-1).id));
        const e = entry("lockFaceLook");
        expect(list.length).toBeLessThanOrEqual(e.maxItems);
        for (const t of list) expect(t.length).toBeLessThanOrEqual(e.maxLength);
    });
    test("each face keeps its own changes; the default leaves no trace; one face can be cleared", () => {
        let t = Faces.tweak([], "quiet", "size", "xl");
        t = Faces.tweak(t, "poster", "weight", "regular");
        expect(Faces.lookOf("quiet", t).size).toBe("xl");
        expect(Faces.lookOf("night", t).size).toBe("m");
        expect(Faces.tweak(t, "quiet", "size", "l")).toEqual(["poster:weight=regular"]);
        expect(Faces.clearFace(t, "poster")).toEqual(["quiet:size=xl"]);
        expect(Faces.changes(t, "quiet")).toEqual({ size: "xl" });
    });
    test("a hand-edited or unknown entry is dropped, never drawn", () => {
        const bad = ["quiet:size=huge", "nope:size=l", "night:picture=sharp", "quiet:colour=red", 4, null, ""];
        expect(Faces.lookOf("quiet", bad)).toEqual(Faces.lookOf("quiet", []));
        expect(Faces.lookOf("__proto__", bad).face).toBe("quiet");
        expect(Faces.tweak(bad, "quiet", "size", "s")).toEqual(["quiet:size=s"]);
    });
    test("Listening with nothing playing stands as Quiet, with Quiet's own changes", () => {
        const t = ["quiet:size=xl"];
        expect(Faces.drawn("listen", t, { music: true }).face).toBe("listen");
        expect(Faces.drawn("listen", t, { music: false })).toMatchObject({ face: "quiet", size: "xl", chosen: "listen" });
    });
    test("the clock always fits: every size, screen and text size", () => {
        for (const [w, h] of [[1366, 768], [1920, 1080], [3440, 1440], [1080, 1920], [800, 480]])
            for (const f of Faces.FACES) for (const size of ["s", "m", "l", "xl"]) for (const text of [1, 1.2, 2]) {
                const per = 2.6, px = Faces.clockPx({ face: f.id, size }, w, h, text, per);
                expect(px).toBeGreaterThan(20);
                expect(px * (f.id === "poster" ? per / 2 : per)).toBeLessThanOrEqual(w * 0.87);
                if (f.id === "poster") expect(px * 1.54).toBeLessThan(h * 0.7);
            }
    });
    test("the time ends above the password at every size, screen and text size", () => {
        for (const [w, h] of [[1366, 768], [1440, 810], [1920, 1080], [3440, 1440], [1080, 1920]])
            for (const f of Faces.FACES) for (const text of [1, 1.2, 2]) {
                const floor = h * 0.92 - 76 * text - 24, date = 49 * text + 8, look = Faces.lookOf(f.id, []);
                const most = Faces.clockPx(look, w, h, text, 2.6), px = Faces.fitPx(look, { width: w, height: h }, most, floor, date);
                const block = px * (f.id === "poster" ? 1.63 : 0.83) + date;
                expect(px).toBeGreaterThan(60);
                expect(px).toBeLessThanOrEqual(most);
                expect(Faces.placeOf(look, { width: w, height: h }, { width: 10, height: block }, 24).y + block).toBeLessThanOrEqual(floor + 1);
            }
    });
    test("Geist Mono has no heavy cut, so it isn't offered", () => {
        expect(Faces.choices("weight", { style: "mono" }).map(c => c.id)).toEqual(["regular", "medium"]);
        expect(Faces.choices("weight", { style: "auto" })).toHaveLength(3);
        expect(Faces.weightOf({ style: "mono", weight: "heavy" }, false)).toBe(500);
    });
    test("Night moves a little each minute and comes back within the hour", () => {
        const at = Array.from({ length: 61 }, (_, i) => Faces.wander(i, 48));
        expect(at[60]).toEqual(at[0]);
        expect(new Set(at.map(p => p.x + "," + p.y)).size).toBeGreaterThan(40);
        for (const p of at) { expect(Math.abs(p.x)).toBeLessThanOrEqual(48); expect(Math.abs(p.y)).toBeLessThanOrEqual(24); }
    });
    test("every token the lock names exists", () => {
        const theme = read("shell/config/Theme.qml");
        const missing = [];
        for (const f of readdirSync(new URL("../../shell/modules/lock", import.meta.url)).filter(n => n.endsWith(".qml")))
            for (const m of read("shell/modules/lock/" + f).replace(/\/\/.*$/gm, "").matchAll(/\bTheme\.(\w+)/g))
                if (!new RegExp("(property [\\w.<>]+|function|signal) " + m[1] + "\\b").test(theme)) missing.push(f + " " + m[1]);
        expect(missing).toEqual([]);
    });
});

describe("the hero clock's colour", () => {
    test("Auto takes more of the picture when the clock is large, and stays readable on any of them", () => {
        for (let hue = 0; hue < 6; hue++) for (const l of [0.05, 0.3, 0.6, 0.95]) {
            const mood = { r: l * (hue % 3 === 0 ? 1 : 0.5), g: l * (hue % 3 === 1 ? 1 : 0.5), b: l * (hue % 3 === 2 ? 1 : 0.5) };
            for (const base of [0, 0.12, 0.22, 0.42]) expect(clockInk({ mood, bright: l, dim: l * 0.8, base, rich: true }).contrast).toBeGreaterThanOrEqual(3);
        }
        const green = { mood: { r: 0.1, g: 0.35, b: 0.2 }, bright: 0.3, dim: 0.1, accent: { r: 0.5, g: 0.5, b: 0.5 } };
        const white = { r: 1, g: 1, b: 1 };
        expect(contrast(clockInk({ ...green, rich: true }), white)).toBeGreaterThan(contrast(clockInk(green), white));
    });
});

describe("the clock behind the picture's subject", () => {
    const whole = { x: 0, y: 0, z: 1, w: 1 };
    const hill = Array.from({ length: 36 }, (_, y) => Array.from({ length: 64 }, (_, x) => (y > 14 + Math.abs(x - 34) * 0.5 ? "9" : "0")).join(""));
    test("it finds a height where something stands in front and every digit still reads", () => {
        const got = Depth.place(hill, whole, { width: 0.44, height: 0.23 }, 0.12, 0.42);
        expect(got.deep).toBe(true);
        expect(got.hidden).toBeGreaterThanOrEqual(Depth.TOTAL_LEAST);
        expect(got.hidden).toBeLessThanOrEqual(Depth.TOTAL_MOST);
        for (let i = 0; i < 4; i++) expect(Depth.covered(hill, whole, 0.28 + i * 0.11, got.y, 0.39 + i * 0.11, got.y + 0.23)).toBeLessThanOrEqual(Depth.DIGIT_MOST);
    });
    test("an empty sky, a wall of a picture or a broken answer leaves the clock in front, where it was", () => {
        const none = Array(36).fill("0".repeat(64)), all = Array(36).fill("9".repeat(64));
        for (const cover of [none, all, null, [], ["12", "1"], "x"]) expect(Depth.fit(cover, whole, { width: 0.44, height: 0.23 }, 0.2, 0.42)).toEqual({ y: 0.2, hidden: 0, deep: false, scale: 1 });
    });
    test("a clock too large for the gap gets smaller before it gives up", () => {
        const slot = Array.from({ length: 36 }, (_, y) => Array.from({ length: 64 }, (_, x) => (x < 14 || x > 50 || y > 17 ? "9" : "0")).join(""));
        const got = Depth.fit(slot, whole, { width: 0.8, height: 0.42 }, 0.12, 0.3);
        expect(got.scale).toBeLessThan(1);
    });
    test("the helper's answer is checked before it is used", () => {
        expect(Depth.parse('{"ok":true,"mask":"/c/x.png","cover":["09","90"]}')).toMatchObject({ ok: true, mask: "/c/x.png" });
        for (const bad of ["", "{", '{"ok":true}', '{"ok":true,"mask":"http://x/y.png","cover":["09"]}', '{"ok":true,"mask":"/x","cover":["0a"]}']) expect(Depth.parse(bad).ok).toBe(false);
        for (const why of ["flat", "busy", "tools", "unreadable"]) expect(Depth.reason(why)).not.toMatch(/python|numpy|kuwai-|\//);
    });
    test("nothing is worked out at lock time: the cutout follows the wallpaper and the face", () => {
        const s = read("shell/services/LockDepth.qml");
        expect(s).not.toMatch(/Saver\.|onLocked|Timer/);
        expect(s).toContain('command = ["nice", "-n", "10", Paths.bin + "/kuwai-lock-depth", running]');
        expect(read("shell/modules/lock/LockFace.qml")).toContain("LockDepth.of(wall)");
    });
});

describe("the lock, the login and the screensaver stand their clock in one place", () => {
    const area = { width: 1920, height: 1080 }, block = { width: 700, height: 300 };
    test("in the middle, at the top or at the side, as the face says", () => {
        expect(Faces.placeOf(Faces.lookOf("quiet", []), area, block, 24)).toEqual({ x: 610, y: 1080 * 0.4 - 150 });
        expect(Faces.placeOf(Faces.lookOf("quiet", ["quiet:place=top"]), area, block, 24).y).toBeCloseTo(1080 * 0.11, 6);
        expect(Faces.placeOf(Faces.lookOf("day", []), area, block, 24).x).toBe(Faces.sideOf(1920, 24));
        expect(Faces.placeOf(Faces.lookOf("day", []), { width: 1080, height: 1920 }, block, 24).x).toBe(190);
    });
    test("nobody else works out a size or a place", () => {
        for (const f of ["shell/modules/lock/GreeterView.qml", "shell/modules/screensaver/SaverClock.qml"])
            expect(read(f)).not.toMatch(/clockPx\(|topOf\(|height \* 0\.42|lockClockTop/);
    });
});
