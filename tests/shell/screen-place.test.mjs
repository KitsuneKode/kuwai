import { expect, test } from "bun:test";
import { ASK_MS, card } from "../../shell/services/screenPlace.mjs";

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
