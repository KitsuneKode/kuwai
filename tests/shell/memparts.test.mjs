import { describe, expect, test } from "bun:test";
import { parts } from "../../shell/services/memparts.mjs";

const MiB = 1048576;
const sum = ps => ps.reduce((n, p) => n + p.bytes, 0);

describe("memory in use, by what holds it", () => {
  test("apps, then the compressed swap, then everything else, adding up to what is in use", () => {
    const ps = parts([{ app: "T3 Code", mb: 2700, swapMb: 650, count: 49 }, { app: "Zen", mb: 750, swapMb: 1070, count: 11 }], 15.6e9, 5.04e9, 10.7e9);
    expect(ps.map(p => p.label)).toEqual(["T3 Code", "Zen", "Compressed", "Everything else"]);
    expect(ps.map(p => p.kind)).toEqual(["app", "app", "compressed", "rest"]);
    expect(sum(ps)).toBeCloseTo(15.6e9, -3);
  });
  test("an app's swapped memory is named, not added to the bar", () => {
    const [zen] = parts([{ app: "Zen", mb: 750, swapMb: 1070, count: 11 }], 8e9, 0, 0);
    expect(zen.bytes).toBe(750 * MiB);
    expect(zen.detail).toBe("11 processes · 1.1 GB more swapped out");
    expect(parts([{ app: "x", mb: 10, swapMb: 5, count: 1 }], 8e9, 0, 0)[0].detail).toBe("1 process");
  });
  test("the compressed part says how much it holds", () => {
    const c = parts([], 8e9, 5.04e9, 10.7e9).find(p => p.kind === "compressed");
    expect(c.detail).toBe("11 GB of swapped memory, packed");
  });
  test("the parts never claim more than is in use", () => {
    const ps = parts([{ app: "A", mb: 4000, count: 3 }, { app: "B", mb: 4000, count: 1 }], 5e9, 2e9, 4e9);
    expect(sum(ps)).toBeLessThanOrEqual(5e9);
    expect(ps.map(p => p.label)).toEqual(["A", "B"]);
  });
  test("five apps at most; a sliver of compressed or of the rest is left out", () => {
    const apps = Array.from({ length: 8 }, (_, i) => ({ app: "app" + i, mb: 100, count: 1 }));
    const ps = parts(apps, 5 * 100 * MiB + 1e6, 1e6, 2e6);
    expect(ps.map(p => p.kind)).toEqual(["app", "app", "app", "app", "app"]);
  });
  test("nothing known is nothing drawn but what is in use", () => {
    expect(parts([], 3e9, 0, 0)).toEqual([{ label: "Everything else", bytes: 3e9, kind: "rest", detail: "the kernel, drivers and the system's services" }]);
    expect(parts(null, 0, 0, 0)).toEqual([]);
  });
  test("memory Linux only keeps ready is not blamed on the system", () => {
    const ps = parts([{ app: "A", mb: 1000, count: 3 }], 4e9, 0, 0, 1.5e9);
    expect(ps.map(p => p.kind)).toEqual(["app", "free", "rest"]);
    expect(ps[1].bytes).toBe(1.5e9);
    expect(sum(ps)).toBe(4e9);
    expect(parts([], 1e9, 0, 0, 5e9).map(p => p.kind)).toEqual(["free"]);
  });
});
