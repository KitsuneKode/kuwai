import { describe, expect, test } from "bun:test";
import { existsSync, readFileSync } from "node:fs";
import { surface } from "../helpers/surfaces.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");
const code = p => read(p).split("\n").map(l => l.replace(/\/\/.*$/, "")).join("\n");
const rim = code("shell/shaders/liquidrim.frag");
const pill = code("shell/shaders/squirclepill.frag");
const bar = surface("shell/modules/island/IslandBar.qml");
const notch = read("shell/components/NotchShape.qml");

function reversed(src) {
    const out = [];
    for (const m of src.matchAll(/smoothstep\(\s*([-\d.]+)\s*,\s*([-\d.]+)\s*,/g)) if (Number(m[1]) >= Number(m[2])) out.push(m[0]);
    for (const m of src.matchAll(/smoothstep\(\s*([a-z][\w.]*\s*\*\s*[\d.]+)\s*,\s*0\.0\s*,/g)) out.push(m[0]);
    return out;
}

describe("the rim and the capsules follow GLSL and Qt's premultiplied colours", () => {
    test("no reversed smoothstep bounds", () => {
        expect(reversed(rim)).toEqual([]);
        expect(reversed(pill)).toEqual([]);
        expect(rim).toMatch(/float fall\(float lo, float hi, float x\) \{ return 1\.0 - smoothstep\(lo, hi, x\); \}/);
        expect(pill).toMatch(/float fall\(float lo, float hi, float x\) \{ return 1\.0 - smoothstep\(lo, hi, x\); \}/);
    });

    test("colours are made straight (guarded) before mixing, and multiplied by alpha once", () => {
        for (const src of [rim, pill]) expect(src).toMatch(/vec3 straight\(vec4 c\) \{ return c\.a > 0\.0001 \? c\.rgb \/ c\.a : vec3\(0\.0\); \}/);
        expect(rim).toMatch(/lit = straight\(tint\) \* la;/);
        expect(rim).not.toMatch(/lit = tint\.rgb \* la/);
        expect(pill).toMatch(/vec3 topLift = mix\(fillRgb, vec3\(1\.0\), 0\.045\);/);
        expect(pill).toMatch(/outCol = vec4\(toneRgb \* ha, ha\);/);
        expect(pill).toMatch(/body = over\(vec4\(toneRgb \* ta, ta\), body\);/);
        expect(pill).not.toMatch(/tone\.rgb \* (ha|ta)/);
    });
});

describe("one edge on the expanded notch", () => {
    test("the rim draws NotchShape's corner and ears, not a circle cut inside them", () => {
        expect(rim).toMatch(/const float NOTCH_K = 1\.28;/);
        expect(rim).toMatch(/const float NOTCH_N = 2\.56;/);
        expect(rim).toMatch(/const float EAR_N = 2\.23;/);
        expect(rim).toMatch(/sdFlare\(px, vec2\(0\.0, e\), e\)/);
        expect(rim).not.toMatch(/length\(px - vec2\(0\.0, ear\)\)/);
        expect(rim).toMatch(/const float CARD_K = 1\.18;/);
        expect(code("shell/shaders/glasscard.frag")).toMatch(/min\(r \* 1\.18,/);
        expect(notch).toMatch(/readonly property real k: Math\.min\(r \* 1\.28,/);
        expect(notch).toMatch(/control1X: notch\.e \* 0\.62; control1Y: 0; control2X: notch\.e; control2Y: notch\.e \* 0\.38/);
    });

    test("the island passes the shape's radius unscaled and turns the hairline off under the rim", () => {
        expect(bar).not.toMatch(/shapeRadius \* 1\.2/);
        expect(bar).toMatch(/radius: win\.notch \? win\.shapeRadius : Math\.min\(frame\.height \/ 2, 30\)\n\s*full: win\.notch \? 0 : 1/);
        expect(bar).toMatch(/shape: win\.notch \? "notch" : "glass"\n\s*cornerRadius: win\.notch \? win\.shapeRadius : Math\.min\(frame\.height \/ 2, 30\)/);
        expect(bar).toMatch(/drawStroke: !rim\.visible \|\| rim\.strength < 0\.25/);
        expect(notch).toMatch(/property bool drawStroke: true/);
        expect(notch).toMatch(/strokeWidth: notch\.drawStroke \? 1 : -1/);
    });

    test("both packs are built (qsb, six variants checked by test_shader_portability.py)", () => {
        for (const f of ["liquidrim", "squirclepill"]) expect(existsSync(new URL(`../../shell/shaders/${f}.frag.qsb`, import.meta.url))).toBe(true);
    });

    test("inner cards are concentric with their surfaces", () => {
        const hover = read("shell/modules/island/IslandHover.qml");
        expect(hover).toContain("cardW: Math.min(Theme.sp(380)");
        expect(hover).toMatch(/width: hover\.cardW; height: Theme\.sp\(66\); radius: Theme\.r3\n/);
        expect(hover).toMatch(/ImageEdge \{ radius: Theme\.r1 \}/);
        const split = surface("shell/modules/island/IslandSplit.qml");
        expect(split).toMatch(/MenuSurface \{ anchors\.fill: parent; radius: Theme\.r3 \}/);
    });
});
