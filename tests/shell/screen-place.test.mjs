import { expect, test } from "bun:test";
import { ASK_MS, PLACES, card, placeDetail, placeable } from "../../shell/services/screenPlace.mjs";

test("a new screen is already in use; the card offers the two corrections", () => {
  const picked = [];
  const c = card({ name: "HDMI-A-1", title: "LG TV", detail: "3840 × 2160 · 60 Hz" }, x => picked.push(x));
  expect(c).toMatchObject({ key: "display:HDMI-A-1", title: "LG TV", sub: "To the right · 3840 × 2160 · 60 Hz", ok: true });
  c.act.secondary[1]();
  c.act.primary[1]();
  expect(picked).toEqual(["mirror", "left"]);
  expect(card({ name: "DP-1", title: "DP-1", detail: "" }, () => {}).sub).toBe("Beside your screen, to the right");
  expect(ASK_MS).toBeGreaterThanOrEqual(8000);
});

test("Settings offers a place for every screen but the one the others sit beside", () => {
  const two = [{ name: "DP-3", description: "Acer" }, { name: "eDP-1", description: "Built-in" }];
  expect(placeable(two, "DP-3")).toBe(true);
  expect(placeable(two, "eDP-1")).toBe(false);
  expect(placeable([two[1]], "eDP-1")).toBe(false);
  expect(placeable([], "DP-3")).toBe(false);
  expect(placeDetail("mirror", two)).toBe("Shows the same picture as Built-in");
  expect(placeDetail("left", two)).toBe("To the left of Built-in");
  expect(placeDetail("right", [...two, { name: "DP-4" }])).toBe("To the right of your other screens");
  expect(placeDetail("above", two)).toBe("Above Built-in");
  expect(placeDetail("below", two)).toBe("Below Built-in");
  expect(PLACES.map(p => p.id)).toEqual(["extend", "left", "right", "above", "below", "mirror"]);
});
