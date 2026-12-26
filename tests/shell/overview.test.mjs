import { describe, expect, test } from "bun:test";
import * as L from "../../shell/modules/overview/overview.mjs";

const rec = (address, x, y, w, h, extra = {}) => ({ address, at: [x, y], size: [w, h], floating: false, ...extra });

describe("special workspaces", () => {
  test("each named special gets its own negative id, stable by name", () => {
    const ids = L.specialIds(["special:minimized", "1", "special:special", "special:minimized"]);
    expect(Object.keys(ids).sort()).toEqual(["special:minimized", "special:special"]);
    expect(ids["special:minimized"]).toBe(-1);
    expect(ids["special:special"]).toBe(-2);
    expect(L.spaceId(-1, "special:special", ids)).toBe(-2);
    expect(L.spaceId(4, "4", ids)).toBe(4);
  });

  test("known specials have words and icons, others a capitalised name", () => {
    expect(L.specialInfo("special:special").label).toBe("Scratchpad");
    expect(L.specialInfo("special:minimized").label).toBe("Minimized");
    expect(L.specialInfo("special:music").label).toBe("Music");
    expect(L.spaceLabel({ id: 13, name: "13" })).toBe("3");
    expect(L.spaceLabel({ id: 20, name: "20" })).toBe("10");
  });
});

describe("names", () => {
  test("an app without a desktop entry is named by its class, not its reverse-DNS id", () => {
    expect(L.className("org.gnome.Calculator")).toBe("Calculator");
    expect(L.className("kitty")).toBe("Kitty");
    expect(L.className("")).toBe("");
  });
});

describe("search", () => {
  test("every word must appear in the title, class or app", () => {
    const r = { title: "Release notes — Firefox", cls: "firefox", app: "Firefox" };
    expect(L.matches(r, "")).toBe(true);
    expect(L.matches(r, "fire notes")).toBe(true);
    expect(L.matches(r, "FIRE")).toBe(true);
    expect(L.matches(r, "fire kitty")).toBe(false);
  });
});

describe("packRows", () => {
  test("cards keep their window's shape and stay inside the area", () => {
    const recs = [rec("a", 0, 0, 1600, 900), rec("b", 0, 0, 800, 900), rec("c", 0, 0, 400, 1200)];
    const { rects, scale } = L.packRows(recs, 1600, 800, { gapX: 20, gapY: 20, labelH: 30 });
    expect(scale).toBeGreaterThan(0);
    rects.forEach((r, i) => {
      expect(r.x).toBeGreaterThanOrEqual(0);
      expect(r.y).toBeGreaterThanOrEqual(0);
      expect(r.x + r.w).toBeLessThanOrEqual(1600 + 1);
      expect(r.y + r.h).toBeLessThanOrEqual(800 + 1);
      expect(Math.abs(r.w / r.h - recs[i].size[0] / recs[i].size[1])).toBeLessThan(0.02);
    });
  });

  test("never larger than the window, and a sliver is clamped to 1:4", () => {
    const { rects } = L.packRows([rec("a", 0, 0, 300, 200)], 2000, 1200, { maxScale: 1 });
    expect(rects[0].w).toBe(300);
    const thin = L.packRows([rec("t", 0, 0, 2000, 20)], 1000, 1000).rects[0];
    expect(thin.w / thin.h).toBeCloseTo(4, 1);
  });

  test("many windows break into rows that do not overlap", () => {
    const recs = Array.from({ length: 14 }, (_, i) => rec(String(i), 0, 0, 1200 + i * 40, 800));
    const { rects, rows } = L.packRows(recs, 1800, 900, { gapX: 16, gapY: 16, labelH: 24 });
    expect(rows).toBeGreaterThan(1);
    for (let i = 0; i < rects.length; i++)
      for (let j = i + 1; j < rects.length; j++) {
        const a = rects[i], b = rects[j];
        const apart = a.x + a.w <= b.x || b.x + b.w <= a.x || a.y + a.h <= b.y || b.y + b.h <= a.y;
        expect(apart).toBe(true);
      }
  });

  test("nothing to lay out, or no room, gives nothing", () => {
    expect(L.packRows([], 100, 100).rects).toEqual([]);
    expect(L.packRows([rec("a", 0, 0, 10, 10)], 0, 100).rects).toEqual([]);
  });
});

describe("neighbour", () => {
  const grid = [
    { x: 0, y: 0, w: 100, h: 100 }, { x: 120, y: 0, w: 100, h: 100 }, { x: 240, y: 0, w: 100, h: 100 },
    { x: 60, y: 140, w: 100, h: 100 }, { x: 180, y: 140, w: 100, h: 100 },
  ];
  test("goes to the nearest card in that direction", () => {
    expect(L.neighbour(grid, 0, "right")).toBe(1);
    expect(L.neighbour(grid, 1, "left")).toBe(0);
    expect(L.neighbour(grid, 1, "down")).toBeOneOf([3, 4]);
    expect(L.neighbour(grid, 4, "up")).toBeOneOf([1, 2]);
    expect(L.neighbour(grid, 3, "right")).toBe(4);
  });
  test("nothing there gives -1", () => {
    expect(L.neighbour(grid, 0, "left")).toBe(-1);
    expect(L.neighbour(grid, 0, "up")).toBe(-1);
    expect(L.neighbour(grid, 9, "up")).toBe(-1);
  });
});

describe("keys", () => {
  const Key0 = 0x30;
  test("number keys by position, so Shift does not change them", () => {
    expect(L.digitOf(10, 0x21)).toBe(1);
    expect(L.digitOf(19, 0x29)).toBe(10);
    expect(L.digitOf(0, Key0 + 4)).toBe(4);
    expect(L.digitOf(0, Key0)).toBe(10);
    expect(L.digitOf(0, 0x41)).toBe(0);
  });

  test("cycling walks the windows, then on to the next space that has any", () => {
    const spaces = [{ id: 1 }, { id: 2 }, { id: 3 }, { id: -1 }];
    const counts = { 1: 2, 2: 0, 3: 3 };
    const of = id => counts[id] || 0;
    expect(L.cycleTarget(spaces, of, 1, 0, 2, 1)).toEqual({ ws: 1, index: 1 });
    expect(L.cycleTarget(spaces, of, 1, 1, 2, 1)).toEqual({ ws: 3, index: 0 });
    expect(L.cycleTarget(spaces, of, 3, 0, 3, -1)).toEqual({ ws: 1, index: 1 });
    expect(L.cycleTarget([{ id: -1 }], of, -1, 0, 0, 1)).toBe(null);
  });

  test("the first free workspace in a screen's block", () => {
    expect(L.nextFree([11, 12, 14], 10)).toBe(13);
    expect(L.nextFree([], 20)).toBe(21);
    expect(L.nextFree([1, 2, 3, 4, 5, 6, 7, 8, 9, 10], 0)).toBe(10);
  });
});

describe("where windows are", () => {
  const mon = { x: 0, y: 0, w: 1920, h: 1080 };
  test("visible only when on the screen and shown", () => {
    expect(L.visibleOn(rec("a", 10, 10, 500, 500, { mapped: true }), mon)).toBe(true);
    expect(L.visibleOn(rec("b", -3000, 10, 500, 500, { mapped: true }), mon)).toBe(false);
    expect(L.visibleOn(rec("c", 10, 10, 500, 500, { mapped: true, hidden: true }), mon)).toBe(false);
  });
  test("fullscreen above floating above tiled; reading order is left to right", () => {
    expect(L.stackLevel({ fullscreen: 1 })).toBe(2);
    expect(L.stackLevel({ floating: true })).toBe(1);
    expect(L.stackLevel({ pinned: true })).toBe(1);
    expect(L.stackLevel({})).toBe(0);
    const order = L.spatialOrder([rec("b", 500, 0, 1, 1), rec("a", 0, 0, 1, 1), rec("c", 500, 300, 1, 1)]);
    expect(order.map(r => r.address)).toEqual(["a", "b", "c"]);
  });
});

describe("Mission Control under three fingers", () => {
  test("only kuwai's own event moves it, and a wild number is refused", () => {
    expect(L.swipeOf("kuwai:overview:0.4213")).toEqual({ travel: 0.4213 });
    expect(L.swipeOf("kuwai:overview:-0.2000")).toEqual({ travel: -0.2 });
    expect(L.swipeOf("kuwai:overview:end:3.250")).toEqual({ speed: 3.25 });
    expect(L.swipeOf("kuwai:overview:end:-400")).toEqual({ speed: -12 });
    expect(L.swipeOf("kuwai:overview:cancel")).toEqual({ cancelled: true });
    for (const bad of ["", null, "kuwai:overview:end:cancel", "overview:1", "kuwai:overview:", "kuwai:overview:nan", "kuwai:overview:1e9", "kuwai:overview:end:", "kuwai:overview:1;rm"])
      expect(L.swipeOf(bad)).toBe(null);
  });

  test("it follows the fingers and stops at both ends", () => {
    expect(L.pullAt(0, 0.4)).toBeCloseTo(0.4);
    expect(L.pullAt(0, 1.7)).toBe(1);
    expect(L.pullAt(1, -0.3)).toBeCloseTo(0.7);
    expect(L.pullAt(1, -1.4)).toBe(0);
  });

  test("letting go: past half stays, a flick decides, resting does not", () => {
    expect(L.staysOpen(0.6, 0)).toBe(true);
    expect(L.staysOpen(0.4, 0)).toBe(false);
    expect(L.staysOpen(0.2, 4)).toBe(true);
    expect(L.staysOpen(0.8, -4)).toBe(false);
  });
});
