import { describe, expect, test } from "bun:test";
import { readFileSync, readdirSync, statSync, existsSync } from "node:fs";

const dir = new URL("../../shell/shaders/", import.meta.url);
const frags = readdirSync(dir).filter(f => f.endsWith(".frag")).sort();

const NUM = String.raw`[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?`;
const CALL = new RegExp(String.raw`\bsmoothstep\s*\(\s*(${NUM})\s*,\s*(${NUM})\s*,`, "g");

/**
 * Every smoothstep(a, b, x) whose edges are both number literals and run
 * backwards (a >= b): GLSL leaves those undefined, so drivers may disagree.
 * @param {string} src @returns {{ line: number, a: number, b: number, text: string }[]}
 */
export function reversedSmoothsteps(src) {
  const code = String(src).replace(/\/\*[\s\S]*?\*\//g, m => m.replace(/[^\n]/g, " ")).replace(/\/\/[^\n]*/g, "");
  const out = [];
  for (const m of code.matchAll(CALL)) {
    const a = Number(m[1]), b = Number(m[2]);
    if (a >= b) out.push({ line: code.slice(0, m.index).split("\n").length, a, b, text: m[0] });
  }
  return out;
}

const PENDING = Object.freeze({ "borealis.frag": 2, "dusk.frag": 5, "liquidrim.frag": 3, "squirclepill.frag": 5, "voxring.frag": 1 });

describe("the helper", () => {
  test("finds reversed literal edges, and only those", () => {
    expect(reversedSmoothsteps("float a = smoothstep(0.5, -0.5, d);").map(r => [r.a, r.b])).toEqual([[0.5, -0.5]]);
    expect(reversedSmoothsteps("float a = 1.0 - smoothstep(-0.5, 0.5, d);")).toEqual([]);
    expect(reversedSmoothsteps("float a = smoothstep(px, 0.0, d);")).toEqual([]);
    expect(reversedSmoothsteps("float a = smoothstep(1.0, 1.0, d);").length).toBe(1);
    expect(reversedSmoothsteps("// smoothstep(1.0, 0.0, d)\n/* smoothstep(2.0, 0.0, d) */")).toEqual([]);
    expect(reversedSmoothsteps("x\ny = smoothstep(.3, 1e-2, d);")[0].line).toBe(2);
  });
});

describe("every shader", () => {
  test("there are shaders to check", () => expect(frags.length).toBeGreaterThan(0));
  for (const f of frags) {
    test(f + " ships its compiled .qsb, not empty", () => {
      const qsb = new URL(f + ".qsb", dir);
      expect(existsSync(qsb)).toBe(true);
      expect(statSync(qsb).size).toBeGreaterThan(0);
    });
    test(f + " has no new reversed literal smoothstep", () => {
      const found = reversedSmoothsteps(readFileSync(new URL(f, dir), "utf8"));
      const budget = /** @type {Record<string, number>} */ (PENDING)[f] || 0;
      expect(found.length, found.map(r => f + ":" + r.line + " " + r.text).join("\n")).toBeLessThanOrEqual(budget);
    });
  }
  test("glasscard.frag stays fixed", () => {
    expect(reversedSmoothsteps(readFileSync(new URL("glasscard.frag", dir), "utf8"))).toEqual([]);
    expect(PENDING).not.toHaveProperty("glasscard.frag");
  });
  test("the pending list names real shaders", () => {
    for (const f of Object.keys(PENDING)) expect(frags).toContain(f);
  });
});
