import { describe, expect, test } from "bun:test";
import { INSET, STRIP, deadEdges, landing } from "../../shell/services/screenEdges.mjs";

const at = (name, x, y, width, height) => ({ name, x, y, width, height });
const laptop = at("eDP-1", 0, 360, 1920, 1080);
const acer = at("DP-3", 1920, 0, 2560, 1440);
const brief = list => list.map(e => `${e.screen} ${e.side} ${e.x},${e.y} ${e.width}x${e.height}`);
const inside = (p, s) => p.x >= s.x + STRIP && p.x < s.x + s.width - STRIP && p.y >= s.y + STRIP && p.y < s.y + s.height - STRIP;

describe("the part of an edge with a screen beside it that touches none", () => {
  test("one screen has none", () => {
    expect(deadEdges([laptop])).toEqual([]);
    expect(deadEdges([])).toEqual([]);
    expect(deadEdges(undefined)).toEqual([]);
  });

  test("the taller screen on the right has the 360 px above the laptop", () => {
    expect(brief(deadEdges([laptop, acer]))).toEqual(["DP-3 left 1920,0 2x360"]);
  });

  test("it lands on the laptop's top right corner", () => {
    const [edge] = deadEdges([laptop, acer]);
    expect(landing([laptop, acer], edge, 1921, 100)).toEqual({ screen: "eDP-1", x: 1920 - INSET, y: 360 + INSET });
  });

  test("the taller screen on the left", () => {
    const tall = at("A", 0, 0, 2560, 1440), low = at("B", 2560, 200, 1920, 1080);
    expect(brief(deadEdges([tall, low]))).toEqual(["A right 2558,0 2x200", "A right 2558,1280 2x160"]);
    expect(landing([tall, low], deadEdges([tall, low])[1], 2559, 1400)).toEqual({ screen: "B", x: 2560 + INSET, y: 1280 - INSET });
  });

  test("above and below", () => {
    const wide = at("A", 0, 0, 2560, 1440), under = at("B", 320, 1440, 1920, 1080);
    expect(brief(deadEdges([wide, under]))).toEqual(["A bottom 0,1438 320x2", "A bottom 2240,1438 320x2"]);
    expect(landing([wide, under], deadEdges([wide, under])[0], 10, 1439)).toEqual({ screen: "B", x: 320 + INSET, y: 1440 + INSET });
  });

  test("a rotated screen beside a lying one, and a third above", () => {
    const tall = at("A", 0, 0, 1440, 2560), low = at("B", 1440, 800, 2560, 1440), roof = at("C", 1440, 0, 1280, 800);
    expect(brief(deadEdges([tall, low, roof]))).toEqual(["A right 1438,2240 2x320", "B top 2880,800 1120x2"]);
  });

  test("the notch keeps its place on a top edge", () => {
    const low = at("A", 0, 900, 2560, 1440), roof = at("B", 0, 0, 600, 900);
    expect(brief(deadEdges([low, roof]))).toEqual(["A top 600,900 520x2", "A top 1440,900 1120x2"]);
  });

  test("staggered screens have one each, and neither sends the pointer into the other's", () => {
    const a = at("A", 0, 0, 1920, 1080), b = at("B", 1920, 500, 1920, 1080);
    const edges = deadEdges([a, b]);
    expect(brief(edges)).toEqual(["A right 1918,0 2x500", "B left 1920,1080 2x500"]);
    for (const e of edges) {
      const to = landing([a, b], e, e.x + 1, e.y + 1);
      expect(inside(to, to.screen === "A" ? a : b)).toBe(true);
    }
  });

  test("a gap between screens is crossed at the same height", () => {
    const a = at("A", 0, 0, 1920, 1080), b = at("B", 2000, 0, 1920, 1080);
    const edges = deadEdges([a, b]);
    expect(brief(edges)).toEqual(["A right 1918,0 2x1080", "B left 2000,0 2x1080"]);
    expect(landing([a, b], edges[0], 1919, 500)).toEqual({ screen: "B", x: 2000 + INSET, y: 500 });
  });

  test("two screens stacked beside one: the nearer one wins", () => {
    const main = at("M", 1920, 0, 2560, 2400), up = at("U", 0, 0, 1920, 1000), down = at("D", 0, 1400, 1920, 1000);
    const [edge] = deadEdges([main, up, down]);
    expect(brief([edge])).toEqual(["M left 1920,1000 2x400"]);
    expect(landing([main, up, down], edge, 1921, 1100).screen).toBe("U");
    expect(landing([main, up, down], edge, 1921, 1300).screen).toBe("D");
  });

  test("screens that only meet at a corner stay apart", () => {
    expect(deadEdges([at("A", 0, 0, 1920, 1080), at("B", 1920, 1080, 1920, 1080)])).toEqual([]);
  });

  test("rounded widths at 1.6 and positions left of zero leave no sliver", () => {
    expect(deadEdges([at("A", -1600, 0, 1600, 900), at("B", 0, 0, 1600, 901)])).toEqual([]);
    expect(brief(deadEdges([at("A", -1601, 0, 1600, 900), at("B", 0, 0, 1600, 1000)]))).toEqual(["B left 0,900 2x100"]);
  });

  test("nothing sensible in, nothing out", () => {
    expect(landing([laptop, acer], null, 1, 1)).toBe(null);
    expect(landing([laptop, acer], { screen: "gone", side: "left" }, 1, 1)).toBe(null);
    expect(landing([laptop, acer], deadEdges([laptop, acer])[0], NaN, 1)).toBe(null);
    expect(deadEdges([laptop, at("X", NaN, 0, 10, 10), null])).toEqual([]);
  });
});
